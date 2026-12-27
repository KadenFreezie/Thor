"""Prints the license files found in a folder of source archives. Used by tools/sources.sh."""
import pathlib
import re
import sys
import tarfile
import zipfile

WANTED = re.compile(r"^(copying|licen[sc]e|copyright|notice|patents|ftl)", re.I)
CODE = (".c", ".h", ".cpp", ".cc", ".py", ".html", ".sh", ".cmake", ".in")


def files(path):
    if zipfile.is_zipfile(path):
        with zipfile.ZipFile(path) as z:
            for name in z.namelist():
                if not name.endswith("/"):
                    yield name, lambda name=name: z.read(name)
    else:
        with tarfile.open(path) as t:
            for member in t:
                if member.isfile():
                    yield member.name, lambda member=member: t.extractfile(member).read()


for path in sorted(pathlib.Path(sys.argv[1]).iterdir()):
    try:
        for name, read in files(path):
            parts = pathlib.PurePosixPath(name).parts
            # At the top of the archive, or one folder down.
            if len(parts) <= 3 and WANTED.match(parts[-1]) and not parts[-1].lower().endswith(CODE):
                print(f"\n@@@ {path.name} | {'/'.join(parts[1:])}\n" + read().decode("utf-8", "replace"))
    except (tarfile.TarError, OSError) as problem:
        print(f"{path.name}: {problem}", file=sys.stderr)
