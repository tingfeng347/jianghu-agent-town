"""Run a local Ollama model on Windows with isolated D-drive model storage."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time
import urllib.request

ROOT = Path(__file__).resolve().parents[1]
PORT = 11437


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pull", action="store_true")
    parser.add_argument("--model", default="qwen2.5:1.5b")
    parser.add_argument("--output", type=Path)
    options = parser.parse_args()
    executable = shutil.which("ollama")
    if executable is None:
        parser.error("An existing Ollama installation is required.")
    local = ROOT / ".local"
    temp = local / "ollama-temp"
    temp.mkdir(exist_ok=True)
    models = local / "ollama-models"
    models.mkdir(exist_ok=True)
    address = f"127.0.0.1:{PORT}"
    environment = dict(os.environ, OLLAMA_HOST=address, OLLAMA_MODELS=str(models),
                       OLLAMA_TMPDIR=str(temp), TMP=str(temp), TEMP=str(temp),
                       OLLAMA_NO_CLOUD="1", OLLAMA_VULKAN="0", CUDA_VISIBLE_DEVICES="-1",
                       ROCR_VISIBLE_DEVICES="-1", GGML_VK_VISIBLE_DEVICES="-1")
    base_url = f"http://{address}"
    http = urllib.request.build_opener(urllib.request.ProxyHandler({}))

    def metadata(path):
        with http.open(base_url + path, timeout=1) as response:
            return json.load(response)

    with (local / "logs/model-serve.log").open("w", encoding="utf-8") as log:
        process = subprocess.Popen([executable, "serve"], env=environment, stdout=log,
                                   stderr=subprocess.STDOUT, creationflags=subprocess.CREATE_NO_WINDOW)
        try:
            deadline = time.monotonic() + 90
            while time.monotonic() < deadline:
                if process.poll() is not None:
                    raise RuntimeError("Ollama did not bind the isolated test port")
                try:
                    version = metadata("/api/version")["version"]
                except OSError:
                    time.sleep(.25)
                    continue
                break
            else:
                raise TimeoutError("Ollama did not become ready")
            if options.pull:
                with (local / "logs/model-pull.log").open("w", encoding="utf-8") as pull_log:
                    subprocess.run([executable, "pull", options.model], env=environment, check=True,
                                   stdout=pull_log, stderr=subprocess.STDOUT, timeout=600,
                                   creationflags=subprocess.CREATE_NO_WINDOW)
            model = next((item for item in metadata("/api/tags")["models"] if item["name"] == options.model), None)
            if not model:
                raise RuntimeError("Model has not been downloaded into the project folder")
            print(json.dumps({"ollama_version": version, "name": model["name"],
                              "digest": model["digest"], "size_bytes": model["size"]}), flush=True)
            if options.output:
                subprocess.run([sys.executable, "-B", str(ROOT / "benchmarks/model-eval.py"), "--model", options.model,
                                "--api", f"{base_url}/v1", "--output", str(options.output),
                                "--digest", model["digest"], "--ollama-version", version], check=True)
        finally:
            if process.poll() is None:
                process.terminate()
                process.wait(timeout=8)


if __name__ == "__main__":
    main()
