#!/usr/bin/env python3
"""Verify registered PNG/JPEG in the SDK's ordinary Linux mixed form.

Run against an already-built package-external consumer on a private Xvfb.
Pillow independently decodes the shipped originals for comparisons with X11
window pixels. It is a test dependency only.
"""
from argparse import ArgumentParser
from dataclasses import asdict, replace
import hashlib
import os
from pathlib import Path
import re
import sys
import time

from PIL import Image, ImageOps

from mixed_workspace_run import MixedWorkspace, SCENE, X11, eventually, load_consumer


PNG = "preview-swatch"
JPEG = "preview-jpeg"
ALT = "preview-jpeg-alt"
BROKEN = "preview-corrupt"
FIXTURES = {
    PNG: ("preview-swatch.png", "PNG"),
    JPEG: ("preview-swatch.jpg", "JPEG"),
    ALT: ("preview-swatch-v2.jpg", "JPEG"),
    BROKEN: ("preview-corrupt.jpg", "JPEG"),
}
IMAGE_WIDTH, IMAGE_HEIGHT = 128, 72


class ImageWorkspaceX11(X11):
    def spawn(self, command, label, *, env, cwd=None):
        if label == "images":
            # The ordinary template exposes its generated image catalog in its
            # existing public command-surface mode.
            command = [*command, "--commands"]
        return super().spawn(command, label, env=env, cwd=cwd)


def image_document(operation, *, jpeg=JPEG, version=1, png_mode="fit", jpeg_mode="fill"):
    Node, Property = operation.GeneratedNode, operation.GeneratedProperty

    def image(key, resource, mode, resource_version=1):
        dimensions = (Property("fixedWidth", str(IMAGE_WIDTH)), Property("fixedHeight", str(IMAGE_HEIGHT)))
        if resource is None:
            # Keep a fixed-size slot so the removal can also be verified in the framebuffer.
            return Node(2, "empty-slot", "vertical", None, None, dimensions)
        return Node(2, key, "image", None, None, dimensions + (
            Property("resource", resource), Property("resourceVersion", str(resource_version)),
            Property("contentMode", mode)))

    nodes = (
        Node(0, "workspace", "vertical", None, None, ()),
        Node(1, "cardA", "presetCard", None, None, (Property("title", "Preset A"),)),
        Node(1, "cardB", "presetCard", None, None, (Property("title", "Preset B"),)),
        Node(1, "swatches", "horizontal", None, None, (Property("gap", "12"),)),
        image("png-image", PNG, png_mode),
        image("jpeg-image", jpeg, jpeg_mode, version),
    )
    return operation.GeneratedStructureDocument(2, (), nodes)


def manual_bounds(workspace):
    nodes = {int(match[1]): match for match in SCENE.finditer(workspace.latest_scene())}
    image = nodes.get(1860)
    if image is not None:
        x, y, width, height = map(int, image.group(3, 4, 5, 6))
        dx, dy = map(float, image.group(7, 8))
        return int(x + dx), int(y + dy), width, height
    # The native trace limits non-interactive entries. In the unmodified
    # template the 64px swatch is 10px above the PNG action, left aligned.
    button = nodes.get(1862)
    if button is None:
        return None
    x, y = map(int, button.group(3, 4))
    dx, dy = map(float, button.group(7, 8))
    return int(x + dx), int(y + dy) - 74, 64, 64


def rgb_distance(a, b):
    return max(abs(left - right) for left, right in zip(a, b))


def palette_samples(frame, bitmap, bounds, mode, tolerance):
    """Sample interiors of all four source quadrants and fit/fill side strips."""
    x, y, width, height = bounds
    source_width, source_height = bitmap.size
    scales = (width / source_width, height / source_height)
    scale = min(scales) if mode == "fit" else max(scales)
    drawn_width, drawn_height = source_width * scale, source_height * scale
    left, top = x + (width - drawn_width) / 2, y + (height - drawn_height) / 2
    inner_width, inner_height = min(width, drawn_width), min(height, drawn_height)
    fractions = [(h, v) for v in (.22, .78) for h in (.22, .78)]
    points = [(int(x + width / 2 + (h - .5) * inner_width), int(y + height / 2 + (v - .5) * inner_height))
              for h, v in fractions]
    if mode == "fill":
        points.extend([(x + 8, y + height // 4), (x + width - 9, y + height // 4)])
    elif width > height:
        points.extend((cx, cy) for cx in (int(left) + 3, int(left + drawn_width) - 4)
                      for cy in (y + height // 4, y + 3 * height // 4))
    samples = []
    for cx, cy in points:
        sx = min(source_width - 1, max(0, int((cx + .5 - left) / scale)))
        sy = min(source_height - 1, max(0, int((cy + .5 - top) / scale)))
        expected, actual = bitmap.getpixel((sx, sy)), frame.getpixel((cx, cy))
        samples.append({"window": (cx, cy), "source": (sx, sy), "expected": expected, "actual": actual,
                        "match": rgb_distance(actual, expected) <= tolerance})
    return samples


def aspect_samples(frame, bitmap, bounds, mode, tolerance):
    """Square source fixtures distinguish fit, crop-to-fill, and stretch."""
    x, y, width, height = bounds
    if width == height:
        return []
    assert width > height and bitmap.width == bitmap.height
    if mode == "fit":
        margin = (width - height) // 2
        samples = []
        for cx, sx in ((x + margin - 3, 8), (x + width - margin + 2, 55)):
            # Every fixture has a white quadrant. Pick the more saturated
            # source row on this side so its color differs from the panel.
            source_rows = [(1, bitmap.getpixel((sx, 16))), (3, bitmap.getpixel((sx, 48)))]
            quarter, source = max(source_rows, key=lambda item: max(item[1]) - min(item[1]))
            cy = y + quarter * height // 4
            actual = frame.getpixel((cx, cy))
            samples.append({"window": (cx, cy), "actual": actual, "unclipped_source": source,
                            "match": rgb_distance(actual, source) > 30})
        return samples
    # The two pixels around the central horizontal color boundary distinguish
    # a true aspect-preserving crop from stretching to the rectangular slot.
    cropped = ImageOps.fit(bitmap, (width, height), Image.Resampling.BILINEAR)
    stretched = bitmap.resize((width, height), Image.Resampling.BILINEAR)
    samples = []
    for point in ((width // 8, height // 2 - 1), (width // 8, height // 2)):
        cx, cy = point
        actual = frame.getpixel((x + cx, y + cy))
        expected, stretch = cropped.getpixel(point), stretched.getpixel(point)
        distance = rgb_distance(actual, expected)
        samples.append({"window": (x + cx, y + cy), "actual": actual, "expected_crop": expected,
                        "expected_stretch": stretch,
                        "match": distance <= tolerance and distance < rgb_distance(actual, stretch)})
    # A crop must also leave pixels beyond the declared slot untouched. The
    # uncut square would reach these two neighboring strips.
    uncropped = bitmap.resize((width, width), Image.Resampling.BILINEAR)
    overhang = (width - height) // 2
    for cy in (y - 4, y + height + 3):
        if not 0 <= cy < frame.height:
            continue
        sy = cy - y + overhang
        candidates = [(sx, uncropped.getpixel((sx, sy))) for sx in (width // 4, 3 * width // 4)]
        sx, leaked = max(candidates, key=lambda item: max(item[1]) - min(item[1]))
        actual = frame.getpixel((x + sx, cy))
        samples.append({"window": (x + sx, cy), "actual": actual, "uncropped_source": leaked,
                        "match": rgb_distance(actual, leaked) > 30})
    return samples


def handwritten_corner_samples(frame, bitmap, bounds, tolerance):
    """The ordinary template's square preview declares an 8px corner radius."""
    x, y, width, height = bounds
    assert (width, height) == bitmap.size == (64, 64)
    samples = []
    for corner_x, inner_x, outside_x in ((1, 6, x - 2), (width - 2, width - 7, x + width + 1)):
        for corner_y, inner_y in ((1, 6), (height - 2, height - 7)):
            point = (x + corner_x, y + corner_y)
            corner, nearby = frame.getpixel(point), frame.getpixel((outside_x, point[1]))
            samples.append({"window": point, "actual": corner, "nearby_background": nearby,
                            "match": rgb_distance(corner, nearby) <= 4})
            point = (x + inner_x, y + inner_y)
            inside, expected = frame.getpixel(point), bitmap.getpixel((inner_x, inner_y))
            samples.append({"window": point, "actual": inside, "source_inside_radius": expected,
                            "match": rgb_distance(inside, expected) <= tolerance})
    return samples


def check_pixels(workspace, images, label, checks, *, absent=()):
    """Wait for actual X11 pixels; retain the final sampled frame on failure too."""
    path = workspace.x11.directory / f"{workspace.label}-{label}.ppm"

    def observe():
        workspace.screenshot(label)
        with Image.open(path) as frame:
            screen = frame.convert("RGB")
        results = {}
        for name, resource, bounds, mode in (*checks, *absent):
            x, y, width, height = bounds
            assert x >= 0 and y >= 0 and x + width <= screen.width and y + height <= screen.height, bounds
            bitmap = images[resource]
            tolerance = 8 if resource == PNG else 16
            samples = palette_samples(screen, bitmap, bounds, mode, tolerance)
            expected_to_paint = (name, resource, bounds, mode) in checks
            aspect = aspect_samples(screen, bitmap, bounds, mode, tolerance) if expected_to_paint else []
            corners = handwritten_corner_samples(screen, bitmap, bounds, tolerance) if name == "handwritten" else []
            if expected_to_paint:
                passed = all(sample["match"] for sample in (*samples, *aspect, *corners))
            else:
                # The empty panel can be as light as the white quadrant. The
                # saturated quadrants distinguish stale image pixels from it.
                colored = [s for s in samples if max(s["expected"]) - min(s["expected"]) >= 80]
                assert len(colored) >= 3, colored
                passed = not any(sample["match"] for sample in colored)
            results[name] = {"bounds": bounds, "resource": resource, "mode": mode, "samples": samples,
                             "aspect_samples": aspect, "corner_samples": corners,
                             "expected_to_paint": expected_to_paint, "passed": passed}
        workspace.record(label + "-pixels", {"frame_sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
                                             "observations": results})
        return all(result["passed"] for result in results.values())

    eventually(observe, f"composited window pixels for {label}", seconds=5)


def generated_images(workspace, expected, *, version=None):
    def observe():
        instances = workspace.session.target_instances(workspace.main.target)
        if version is not None and instances.structure_version != version:
            return None
        values = {key: instances.instance(key) for key in expected}
        for key, (resource, state) in expected.items():
            if resource is None:
                if values[key] is not None:
                    return None
            elif values[key] is None or (values[key].resource, values[key].resource_version,
                                        values[key].resource_state) != (resource, 1, state):
                return None
        return values

    try:
        return eventually(observe, f"published generated image status {expected}")
    except AssertionError:
        workspace.record("unexpected-image-states", asdict(workspace.session.target_instances(workspace.main.target)))
        raise


def reveal_images(workspace, generated_keys=(), *, manual=False):
    for _ in range(20):
        instances = workspace.session.target_instances(workspace.main.target)
        bounds = {}
        for key in generated_keys:
            instance = instances.instance(key)
            assert instance is not None and instance.bounds[2:] == (IMAGE_WIDTH, IMAGE_HEIGHT), instance
            bounds[key] = instance.bounds
        if manual:
            bounds["manual"] = manual_bounds(workspace)
        assert all(bounds.values()), bounds
        window = workspace.x11.find(workspace.title)
        client_height = int(window[5])
        top = min(box[1] for box in bounds.values())
        bottom = max(box[1] + box[3] for box in bounds.values())
        # Leave room below the hand-written image for its button row.
        bottom += 40 if manual else 0
        if top >= 0 and bottom <= client_height:
            return bounds
        workspace.wheel("up" if top < 0 else "down", 1)
    raise AssertionError(f"visible image geometry in one viewport: {bounds}")


def click_preview(workspace, node, resource):
    offset = workspace.log.stat().st_size
    workspace.click(node)
    pattern = rf"^PRESET_PREVIEW_RESOURCE key={re.escape(resource)} version=1$"
    eventually(lambda: re.search(pattern, workspace.log.read_bytes()[offset:].decode(errors="replace"), re.M),
               f"normal preview action selected {resource}")


def assert_owner_is_unchanged(workspace, editor, a, b, label):
    actual_a = workspace.form("cardA", label + "-a")
    actual_b = workspace.form("cardB", label + "-b")
    interaction = workspace.interaction()
    workspace.record(label + "-focus", interaction.raw)
    assert interaction.value("WINDOW_FOCUS") == (editor.semantic_id,), interaction.raw
    assert actual_a == a and actual_b == b, (actual_a, actual_b)
    newest = workspace.session.target_instances(workspace.main.target).instance("cardA", "name")
    assert (newest.node_id, newest.owner_resource_id) == (editor.node_id, editor.owner_resource_id), newest


def without_interaction_projection(form):
    fields = tuple(replace(field, focused=None, selection_start=None, selection_end=None) for field in form.fields)
    return replace(form, fields=fields)


def click_owner_action(workspace, name, owner):
    action = workspace.session.target_instances(workspace.main.target).instance("cardA", name)
    assert action is not None and action.owner_resource_id == owner and action.control_enabled, action
    workspace.reveal(action.node_id)
    workspace.record(name + "-button", asdict(action))
    workspace.click(action.node_id)


def reject_unregistered_version(workspace, operation):
    base = workspace.main.snapshot()
    refused = workspace.main.submit_document(image_document(operation, version=2), base.accepted_structure_version)
    result = None
    if refused.candidate_token:
        result = workspace.main.wait_for_candidate_result(refused.ticket(), timeout_ms=6000)
    workspace.record("unregistered-version", {"submit": asdict(refused), "result": asdict(result) if result else None})
    if result is None:
        assert not refused.applied and refused.reason == "image_resource_version_mismatch", refused
    else:
        assert result.outcome == "terminal" and result.last_state.terminal_state == "REJECTED", result
        assert result.last_state.reason == "image_resource_version_mismatch", result
    after = workspace.main.snapshot()
    assert after.accepted_structure_version == base.accepted_structure_version
    assert after.structure_text == base.structure_text


def run(args):
    sys.path.insert(0, str(args.sdk / "framework/cjgui/shared_operation_core"))
    import cjgui_generated_client as operation
    from cjgui_ui_document import read_ui_document

    assert load_consumer(args.app).GeneratedUiSession is operation.GeneratedUiSession
    args.evidence.mkdir(mode=0o700)
    x11 = ImageWorkspaceX11(args.tools, args.evidence, f":{args.display}", args.toolchain)
    x11.sdk_env["CJGUI_LINUX_IMAGE_TRACE"] = "1"
    docpath = args.evidence / "Image preview interface.cjgui"
    try:
        x11.start()
        workspace = MixedWorkspace(x11, args.app, "images", docpath, operation)
        capabilities = workspace.main.capabilities()
        workspace.record("catalog", asdict(capabilities))
        assert capabilities.component("image") and capabilities.component("presetCard")
        images, fixtures = {}, {}
        for key, (filename, kind) in FIXTURES.items():
            declared = capabilities.image_resource(key, 1)
            assert declared is not None and declared.content_type.upper() == kind, declared
            path = args.app / filename
            original = path.read_bytes()
            (args.evidence / filename).write_bytes(original)
            fixtures[key] = {"filename": filename, "kind": kind, "sha256": hashlib.sha256(original).hexdigest()}
            if key != BROKEN:
                with Image.open(path) as bitmap:
                    assert bitmap.format == kind, bitmap.format
                    images[key] = bitmap.convert("RGB")
                fixtures[key]["size"] = images[key].size
        workspace.record("fixture-identity", fixtures)

        samples = [{"step": "before images", **workspace.sample()}]
        before_resize = workspace.interaction().integer("WINDOW_SCENE_VERSION")
        x11.native("x11-mixed-peer", "resize", workspace.window, 1000, 950)
        eventually(lambda: x11.find(workspace.title)[5] == "950", "private tall X11 viewport")
        eventually(lambda: workspace.interaction().integer("WINDOW_SCENE_VERSION") > before_resize,
                   "accepted private viewport resize")
        workspace.click(1904)
        eventually(lambda: manual_bounds(workspace), "developer preview open")
        document = image_document(operation)
        accepted = workspace.accepted(workspace.main, document, "dual-image-candidate")
        states = {"png-image": (PNG, "ready"), "jpeg-image": (JPEG, "ready")}
        dual = generated_images(workspace, states, version=accepted.accepted_version)
        workspace.record("ready-colocated", {key: asdict(item) for key, item in dual.items()})
        both = reveal_images(workspace, tuple(states), manual=True)
        click_preview(workspace, 1862, PNG)
        check_pixels(workspace, images, "handwritten-png-and-generated-pair", (
            ("handwritten", PNG, both["manual"], "fill"),
            ("generated-png", PNG, both["png-image"], "fit"),
            ("generated-jpeg", JPEG, both["jpeg-image"], "fill"),
        ))
        for label, node, resource in (("handwritten-jpeg", 1863, JPEG), ("handwritten-alternate", 1864, ALT)):
            click_preview(workspace, node, resource)
            check_pixels(workspace, images, label, (("handwritten", resource, both["manual"], "fill"),))
        click_preview(workspace, 1866, BROKEN)
        workspace.line(r"^CJGUI_LINUX_IMAGE (?:failed|settle) key=preview-corrupt\n1\n[^\n]* reason=")
        check_pixels(workspace, images, "handwritten-damaged", (
            ("generated-png", PNG, both["png-image"], "fit"),
            ("generated-jpeg", JPEG, both["jpeg-image"], "fill"),
        ), absent=(("old-handwritten", ALT, both["manual"], "fill"),))
        click_preview(workspace, 1863, JPEG)
        check_pixels(workspace, images, "handwritten-recovered", (("handwritten", JPEG, both["manual"], "fill"),))
        samples.append({"step": "after handwritten recovery", **workspace.sample()})

        editor = workspace.session.target_instances(workspace.main.target).instance("cardA", "name")
        assert editor is not None
        workspace.reveal(editor.node_id, direction="up")
        draft = "preview draft"
        workspace.replace(editor.node_id, draft)
        eventually(lambda: workspace.job("cardA").draft == draft, "genuine XTest draft in card A")
        a = workspace.form("cardA", "draft-before")
        b = workspace.form("cardB", "other-owner-before")
        assert editor.owner_resource_id == a.owner_resource_id != b.owner_resource_id
        assert workspace.job("cardA").applied != draft
        assert_owner_is_unchanged(workspace, editor, a, b, "before-replacement")

        reject_unregistered_version(workspace, operation)
        assert_owner_is_unchanged(workspace, editor, a, b, "after-rejected-version")
        replacements = (
            ("generated-switched", ALT, "fill", "fit", "ready"),
            ("generated-damaged", BROKEN, "fill", "fit", "failed"),
            ("generated-recovered", ALT, "fill", "fit", "ready"),
            ("generated-removed", None, "fill", "fit", None),
            ("generated-readded", JPEG, "fit", "fill", "ready"),
        )
        for label, resource, png_mode, jpeg_mode, state in replacements:
            updated = image_document(operation, jpeg=resource, png_mode=png_mode, jpeg_mode=jpeg_mode)
            accepted = workspace.accepted(workspace.main, updated, label + "-candidate")
            checked = generated_images(workspace, {"png-image": (PNG, "ready"), "jpeg-image": (resource, state)},
                                       version=accepted.accepted_version)
            workspace.record(label + "-states", {key: asdict(item) if item else None for key, item in checked.items()})
            assert_owner_is_unchanged(workspace, editor, a, b, label)
            second = "empty-slot" if resource is None else "jpeg-image"
            bounds = reveal_images(workspace, ("png-image", second))
            checks = [("generated-png", PNG, bounds["png-image"], png_mode)]
            absent = []
            if state == "ready":
                checks.append(("generated-jpeg", resource, bounds[second], jpeg_mode))
            else:
                absent.append(("removed-or-failed", ALT, bounds[second], "fit"))
            check_pixels(workspace, images, label, checks, absent=absent)
            assert_owner_is_unchanged(workspace, editor, a, b, label + "-painted")
            samples.append({"step": label, **workspace.sample()})

        start = time.monotonic()
        workspace.key("End")
        workspace.type(" continued")
        applied_value = draft + " continued"
        eventually(lambda: workspace.job("cardA").draft == applied_value, "XTest key sequence kept the original focus")
        key_latency_ms = (time.monotonic() - start) * 1000
        click_owner_action(workspace, "apply", a.owner_resource_id)
        eventually(lambda: workspace.job("cardA").applied == applied_value, "XTest Apply committed card A")
        post_apply = workspace.form("cardA", "after-apply")
        assert post_apply.applied_version > a.applied_version and workspace.job("cardA").applied == applied_value
        workspace.reveal(editor.node_id, direction="up")
        workspace.replace(editor.node_id, "temporary cancel")
        eventually(lambda: workspace.job("cardA").draft == "temporary cancel", "new XTest input after apply")
        click_owner_action(workspace, "cancel", a.owner_resource_id)
        eventually(lambda: workspace.job("cardA").draft == applied_value, "XTest Cancel restored the applied value")
        final_a = workspace.form("cardA", "after-cancel")
        assert final_a.draft_version == final_a.applied_version
        assert [field.applied for field in final_a.fields] == [field.applied for field in post_apply.fields]
        assert not next(action.available for action in final_a.actions if action.name == "CANCEL_DRAFT")
        after_b = workspace.form("cardB", "other-owner-after")
        # Native clicks can change window focus and selection. The other
        # owner's values, validation, actions and versions must stay intact.
        assert without_interaction_projection(after_b) == without_interaction_projection(b)
        samples.append({"step": "after XTest edit, Apply, Cancel", **workspace.sample()})
        workspace.record("workload", {"clock_ticks_per_second": os.sysconf("SC_CLK_TCK"),
                                        "input_to_public_readback_ms": key_latency_ms,
                                        "samples": samples})
        workspace.press_close_prompt()
        workspace.reveal(434, direction="up")
        workspace.click(434)
        workspace.line(r"^PRESET_UI_CLOSE save_all=done closing$")
        workspace.close(send=False)
        saved = read_ui_document(docpath)
        assert operation.same_structure(saved.structure_document().nodes, document.nodes)
        workspace.record("saved-document", saved.to_dict())
        print(f"PASS ordinary Linux mixed-form PNG/JPEG and edit continuity: {args.evidence}")
    finally:
        x11.cleanup()


def main():
    parser = ArgumentParser(description=__doc__)
    for name in ("sdk", "app", "toolchain", "tools", "evidence"):
        parser.add_argument(name, type=lambda path: Path(path).resolve())
    parser.add_argument("--display", type=int, default=96)
    run(parser.parse_args())


if __name__ == "__main__":
    main()
