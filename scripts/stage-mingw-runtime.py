"""Stage the MinGW DLLs imported by the game beside its executable."""
from pathlib import Path
import os
import re
import shutil
import subprocess
import sys


def stage(executable, objdump, directories):
    pending = [executable]
    seen = set()
    system = Path(os.environ["SystemRoot"]) / "System32"
    while pending:
        binary = pending.pop()
        imports = subprocess.check_output([objdump, "-p", binary], text=True, errors="replace")
        for name in re.findall(r"^\s*DLL Name:\s*(\S+)", imports, re.MULTILINE):
            key = name.lower()
            if key in seen:
                continue
            seen.add(key)
            source = next((d / name for d in directories if (d / name).is_file()), None)
            if source is None:
                if key.startswith(("api-ms-", "ext-ms-")) or (system / name).is_file():
                    continue
                raise FileNotFoundError(f"{binary.name} requires {name} in the configured build prefixes")
            destination = executable.parent / name
            shutil.copy2(source, destination)
            pending.append(destination)


if __name__ == "__main__":
    stage(Path(sys.argv[1]), sys.argv[2], list(map(Path, sys.argv[3:])))
