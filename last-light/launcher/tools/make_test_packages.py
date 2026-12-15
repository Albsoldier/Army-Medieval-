#!/usr/bin/env python3
"""Last Light launcher, step 2 tests: builds test game files and packages (no real game).
A stand-in LastLight.exe is a minimal Windows-program header with a version resource
(what the launcher reads), padded to a few MB; LastLight.pck is random bytes.
usage: make_test_packages.py <out folder>"""
import io, os, struct, sys, zipfile, random

OUT = sys.argv[1]
os.makedirs(OUT, exist_ok=True)
rnd = random.Random(20261215)


def fake_exe(version, size=3 * 1024 * 1024):
    a, b, c = (int(x) for x in version.split('.'))
    pe_at = 0x80
    rsrc_at = 0x400
    rsrc = bytearray(512)
    # VS_FIXEDFILEINFO: signature, struct version, FileVersionMS, FileVersionLS
    struct.pack_into('<IIII', rsrc, 64, 0xFEEF04BD, 0x00010000, (a << 16) | b, c << 16)
    head = bytearray(rsrc_at)
    head[0:2] = b'MZ'
    struct.pack_into('<I', head, 0x3C, pe_at)
    head[pe_at:pe_at + 4] = b'PE\0\0'
    struct.pack_into('<HH', head, pe_at + 4, 0x8664, 1)          # machine, one section
    struct.pack_into('<H', head, pe_at + 20, 0)                  # no optional header
    sec = pe_at + 24
    head[sec:sec + 8] = b'.rsrc\0\0\0'
    struct.pack_into('<IIII', head, sec + 8, 512, 0x1000, 512, rsrc_at)
    body = bytes(head) + bytes(rsrc)
    return body + bytes(rnd.getrandbits(8) for _ in range(min(4096, size - len(body)))) + bytes(max(0, size - len(body) - 4096))


def write(name, data):
    open(os.path.join(OUT, name), 'wb').write(data)


old_exe, new_exe = fake_exe('0.1.0'), fake_exe('0.2.0')
old_pck = bytes(rnd.getrandbits(8) for _ in range(256 * 1024)) + bytes(1024 * 1024)
new_pck = bytes(rnd.getrandbits(8) for _ in range(256 * 1024)) + b'\1' * (2 * 1024 * 1024)
wrong_ver_exe = fake_exe('0.3.0')
os.makedirs(os.path.join(OUT, 'installed'), exist_ok=True)
write('installed/LastLight.exe', old_exe)
write('installed/LastLight.pck', old_pck)
write('new_LastLight.exe', new_exe)
write('new_LastLight.pck', new_pck)
write('wrong_LastLight.exe', wrong_ver_exe)
readme = b'Last Light 0.2.0 for Windows\r\n'
top = 'LastLight-0.2.0-windows-x86_64/'


def zipit(name, entries):
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, 'w', zipfile.ZIP_DEFLATED) as z:
        for n, data in entries:
            z.writestr(zipfile.ZipInfo(n), data)
    write(name, buf.getvalue())


good = [(top, b''), (top + 'LastLight.exe', new_exe), (top + 'LastLight.pck', new_pck), (top + 'README.txt', readme)]
zipit('good.zip', good)
zipit('good_root.zip', [('LastLight.exe', new_exe), ('LastLight.pck', new_pck)])
zipit('bad_extra.zip', good + [(top + 'evil.dll', b'MZ evil')])
zipit('bad_script.zip', good + [(top + 'install.bat', b'del /s /q %APPDATA%\\LastLight')])
zipit('bad_traversal.zip', [('../LastLight.exe', new_exe), (top + 'LastLight.pck', new_pck), (top + 'LastLight.exe', new_exe)])
zipit('bad_absolute.zip', [('/LastLight.exe', new_exe), ('LastLight.pck', new_pck)])
zipit('bad_backslash.zip', [('LastLight-0.2.0\\LastLight.exe', new_exe), ('LastLight.pck', new_pck)])
zipit('bad_drive.zip', [('C:/Windows/LastLight.exe', new_exe), ('LastLight.pck', new_pck)])
zipit('bad_noexe.zip', [(top + 'LastLight.pck', new_pck)])
zipit('bad_nopck.zip', [(top + 'LastLight.exe', new_exe)])
zipit('bad_version.zip', [(top + 'LastLight.exe', wrong_ver_exe), (top + 'LastLight.pck', new_pck)])
zipit('bad_content.zip', [(top + 'LastLight.exe', new_exe), (top + 'LastLight.pck', new_pck[:-10] + b'tampered!!')])
write('invalid.zip', bytes(rnd.getrandbits(8) for _ in range(300 * 1024)))
print('packages in', OUT)
