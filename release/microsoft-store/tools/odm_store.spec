# PyInstaller spec for the Microsoft Store package.
#
# Differs from ../../../odm.spec in one way: it builds a folder rather than a
# single exe. Inside an MSIX the files are already installed, so unpacking
# everything to %TEMP% on every launch would only slow the start down.
import os

import customtkinter

ROOT = os.path.abspath(os.path.join(SPECPATH, '..', '..', '..'))


def at(*parts):
    return os.path.join(ROOT, *parts)


a = Analysis(
    [at('main.py')],
    pathex=[ROOT],
    binaries=[],
    datas=[
        (os.path.dirname(customtkinter.__file__), 'customtkinter/'),
        (at('odm', 'icons'), 'icons'),
        (at('odm', 'assets'), 'assets'),
        (at('extension'), 'extension'),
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
