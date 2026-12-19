# PyInstaller spec for the Microsoft Store package.
#
# Differs from ../../../odm.spec in one way: it builds a folder rather than a
# single exe. Inside an MSIX the files are already installed, so unpacking
# everything to %TEMP% on every launch would only slow the start down.
import os
import sys

import customtkinter

ROOT = os.path.abspath(os.path.join(SPECPATH, '..', '..', '..'))


def at(*parts):
    return os.path.join(ROOT, *parts)


# The Store package carries a copy of the extension without the sites the
# Store build declines (see odm.store.make_store_extension).
sys.path.insert(0, ROOT)
from odm.store import make_store_extension  # noqa: E402

STORE_EXTENSION = make_store_extension(at('extension'), at('build', 'msstore', 'extension'))


a = Analysis(
    [at('main.py')],
    pathex=[ROOT],
    binaries=[],
    datas=[
        (os.path.dirname(customtkinter.__file__), 'customtkinter/'),
        (at('odm', 'icons'), 'icons'),
        (at('odm', 'assets'), 'assets'),
        (str(STORE_EXTENSION), 'extension'),
    ],
    hiddenimports=['PIL._tkinter_finder'],
    hookspath=[],
    runtime_hooks=[],
    excludes=['matplotlib', 'numpy', 'pandas', 'scipy', 'pytest', 'setuptools'],
    noarchive=False,
)

pyz = PYZ(a.pure)

exe = EXE(
    pyz,
    a.scripts,
    [],
    exclude_binaries=True,
    name='ODM',
    debug=False,
    strip=False,
    upx=False,
    console=False,
    icon=at('odm', 'icons', 'app.ico'),
    version=at('version_info.txt'),
)

coll = COLLECT(exe, a.binaries, a.datas, strip=False, upx=False, name='ODM')
