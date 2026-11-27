import csv
import ctypes
import os
from pathlib import Path
import socket
import subprocess
import tempfile
import threading
import unittest

import client


class LoopbackTransportTests(unittest.TestCase):
    def test_sid_trust_rejects_other_owner(self):
        trusted = ('SYSTEM', 'Administrators')
        equal = lambda a, b: a == b
        for sid in ('user', *trusted):
            self.assertTrue(client._windows_sid_is_trusted(sid, 'user', trusted, equal))
        for sid in ('Everyone', 'another user', 'Users'):
            self.assertFalse(client._windows_sid_is_trusted(sid, 'user', trusted, equal))

    def test_real_loopback_exchange_keeps_framing(self):
        listener = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        listener.bind(('127.0.0.1', 0))
        listener.listen(1)
        listener.settimeout(3)
        observed = []
        def server():
            with listener:
                conn, _ = listener.accept()
                with conn:
                    observed.append(client.read_frame(conn))
                    conn.sendall(client.frame('response'))
        thread = threading.Thread(target=server, daemon=True)
        thread.start()
        try:
            endpoint = f'tcp://127.0.0.1:{listener.getsockname()[1]}'
            self.assertEqual(client.exchange({'socket_path': endpoint}, 'AUTH secret', 2), 'response')
        finally:
            thread.join(timeout=3)
        self.assertEqual(observed, ['AUTH secret'])

    def test_rejects_noncanonical_and_invalid_tcp_addresses(self):
        for endpoint in ('tcp://localhost:1', 'tcp://127.0.0.2:1', 'tcp://127.0.0.1:0',
                         'tcp://127.0.0.1:65536', 'tcp://127.0.0.1:+1',
                         'tcp://127.0.0.1:01', 'tcp://127.0.0.1:1/path',
                         'tcp://127.0.0.1:1?x', 'tcp://[::1]:1'):
            with self.subTest(endpoint=endpoint), self.assertRaises(ValueError):
                client.exchange({'socket_path': endpoint}, 'x', 0)


@unittest.skipUnless(os.name == 'nt', 'requires native Windows DACL APIs')
class WindowsDescriptorAclTests(unittest.TestCase):
    def test_private_descriptor_and_everyone_read_grant(self):
        # Exercise real Windows file security and the same public parser.
        rows = list(csv.reader(subprocess.check_output(
            ['whoami', '/user', '/fo', 'csv', '/nh'], text=True).splitlines()))
        sid = rows[0][1]
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'connection.cjgui'
            def line(label, text):
                data = text.encode('utf-8')
                return f'{label} {len(data)} {data.hex()}'
            path.write_text('\n'.join([
                'PROTOCOL CJGUI_SHARED_OPERATION/2',
                line('SOCKET_PATH_UTF8_HEX', 'tcp://127.0.0.1:1234'),
                line('CAPABILITY_UTF8_HEX', 'secret'),
                line('CALLER_UTF8_HEX', 'caller'), 'END', '']), encoding='utf-8')
            def acl(*args):
                subprocess.run(['icacls', str(path), *args], check=True,
                               stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            acl('/inheritance:r', '/grant:r', f'*{sid}:(F)')
            # OWNER RIGHTS is applicable to the already-validated file owner.
            acl('/grant:r', '*S-1-3-4:(F)')
            self.assertEqual(client.parse_descriptor(path)['capability'], 'secret')
            acl('/grant', '*S-1-1-0:(R)')
            with self.assertRaisesRegex(ValueError, 'DACL'):
                client.parse_descriptor(path)


    def test_administrators_owner_allows_private_and_rejects_everyone(self):
        if not ctypes.windll.shell32.IsUserAnAdmin():
            self.skipTest('requires elevated token to assign Administrators owner')
        rows = list(csv.reader(subprocess.check_output(
            ['whoami', '/user', '/fo', 'csv', '/nh'], text=True).splitlines()))
        sid = rows[0][1]
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'connection.cjgui'
            def line(label, text):
                data = text.encode('utf-8')
                return f'{label} {len(data)} {data.hex()}'
            path.write_text('\n'.join([
                'PROTOCOL CJGUI_SHARED_OPERATION/2',
                line('SOCKET_PATH_UTF8_HEX', 'tcp://127.0.0.1:1234'),
                line('CAPABILITY_UTF8_HEX', 'secret'),
                line('CALLER_UTF8_HEX', 'caller'), 'END', '']), encoding='utf-8')
            def acl(*args):
                subprocess.run(['icacls', str(path), *args], check=True,
                               stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            acl('/inheritance:r', '/grant:r', f'*{sid}:(F)')
            acl('/setowner', '*S-1-5-32-544')
            self.assertEqual(client.parse_descriptor(path)['capability'], 'secret')
            acl('/grant', '*S-1-1-0:(R)')
            with self.assertRaisesRegex(ValueError, 'DACL'):
                client.parse_descriptor(path)


if __name__ == '__main__':
    unittest.main()
