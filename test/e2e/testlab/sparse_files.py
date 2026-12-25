"""Files with holes in them, copied and read without filling the holes.

A virtual machine's empty disk of 32 GB takes no room, and copied byte by byte
it takes 32 GB: more than the lab's machine has. So a copy keeps the holes, and
a digest leaves out what is all zeros, whether it is written or a hole: a file
and its copy read the same however each disk keeps them.
"""

from __future__ import annotations

import errno
import hashlib
import os
import shutil
from collections.abc import Iterator
from pathlib import Path

CHUNK = 1024 * 1024


def _written(handle: int, size: int) -> Iterator[int]:
    """Where the chunks that are not a hole begin."""
    at = 0
    while at < size:
        try:
            data = os.lseek(handle, at, os.SEEK_DATA)
        except OSError as error:
            if error.errno == errno.ENXIO:
                return
            raise
        end = os.lseek(handle, data, os.SEEK_HOLE)
        start = max(at, data - data % CHUNK)
        yield from range(start, end, CHUNK)
        # Whole chunks only, so that where a disk puts a hole changes nothing.
        at = max(end + -end % CHUNK, start + CHUNK)


def digest(path: Path) -> str:
    said = hashlib.sha256()
    with path.open("rb", buffering=0) as source:
        size = os.fstat(source.fileno()).st_size
        said.update(str(size).encode())
        for at in _written(source.fileno(), size):
            chunk = os.pread(source.fileno(), CHUNK, at)
            if chunk.count(0) != len(chunk):
                said.update(b"@%d:" % at)
                said.update(chunk)
    return said.hexdigest()


def copy(source: str, destination: str) -> str:
    """`shutil.copy2`, for a file that may have holes."""
    facts = os.stat(source)
    if facts.st_blocks * 512 >= facts.st_size:
        return shutil.copy2(source, destination)
    with open(source, "rb", buffering=0) as given:
        with open(destination, "wb", buffering=0) as taken:
            os.truncate(taken.fileno(), facts.st_size)
            for at in _written(given.fileno(), facts.st_size):
                chunk = os.pread(given.fileno(), CHUNK, at)
                if chunk.count(0) != len(chunk):
                    os.pwrite(taken.fileno(), chunk, at)
    shutil.copystat(source, destination)
    return destination
