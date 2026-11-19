"""Start the original FastAPI app on a local ephemeral port in offline mode."""
import argparse
import json
import os
from pathlib import Path
import shutil
import socket
import subprocess
import sys
import time
from urllib.error import URLError
from urllib.request import ProxyHandler, Request, build_opener

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--godot', choices=['headless', 'window'])
options = parser.parse_args()
root = Path(__file__).resolve().parents[1]
source = root / 'upstream/hello-agents/code/chapter15/Helloagents-AI-Town/backend'
backend = root / '.local/upstream-runtime/backend'
if not backend.exists():
    shutil.copytree(source, backend)
log_path = root / '.local/logs/upstream-api.log'
# Keep the application away from model providers and local secrets during this test.
env = os.environ.copy()
for key in list(env):
    if key.endswith(('_PROXY', '_API_KEY', '_TOKEN')):
        env.pop(key, None)
env.update(NO_PROXY='127.0.0.1,localhost,::1', LLM_API_KEY='', OPENAI_API_KEY='', LLM_PROVIDER='openai',
           LLM_BASE_URL='http://127.0.0.1:1/v1/', OPENAI_BASE_URL='http://127.0.0.1:1/v1/',
           QDRANT_URL='http://127.0.0.1:1', NEO4J_URI='bolt://127.0.0.1:1',
           HF_HUB_OFFLINE='1', TRANSFORMERS_OFFLINE='1', PYTHONUTF8='1',
           HF_HOME=str(root / '.local/huggingface'), TEMP=str(root / '.local/temp'),
           TMP=str(root / '.local/temp'))
opener = build_opener(ProxyHandler({}))
with socket.socket() as sock:
    sock.bind(('127.0.0.1', 8000 if options.godot else 0))
    port = sock.getsockname()[1]


def request(path, data=None):
    body = json.dumps(data).encode() if data is not None else None
    url = f'http://127.0.0.1:{port}/{path}'
    with opener.open(Request(url, data=body, headers={'Content-Type': 'application/json'}), timeout=8) as response:
        return json.load(response)


with log_path.open('w', encoding='utf-8') as log, subprocess.Popen(
        [sys.executable, '-B', '-m', 'uvicorn', 'main:app', '--host', '127.0.0.1', '--port', str(port)],
        cwd=backend, env=env, stdout=log, stderr=subprocess.STDOUT) as process:
    try:
        end = time.monotonic() + 45
        while process.poll() is None and time.monotonic() < end:
            try:
                health = request('health')
                break
            except URLError:
                time.sleep(0.25)
        else:
            raise RuntimeError(f'Original FastAPI failed to start. See {log_path}')
        npcs = request('npcs')
        reply = request('chat', {'npc_name': npcs['npcs'][0]['name'], 'message': '你好'})
        if health.get('status') != 'healthy' or npcs['total'] < 1 or not reply['success'] or '模拟模式' not in reply['message']:
            raise AssertionError('Expected healthy API, available NPCs and a simulated reply')
        result = json.dumps({'health': health['status'], 'npcs': npcs['total'], 'chat_success': reply['success'],
                             'reply': reply['message']}, ensure_ascii=False)
        log_path.with_name('upstream-smoke.json').write_text(result + '\n', encoding='utf-8')
        print(result)
        if options.godot:
            source_client = source.parent / 'helloagents-ai-town'
            runtime_client = root / '.local/upstream-client'
            if not runtime_client.exists():
                shutil.copytree(source_client, runtime_client)
            config = runtime_client / 'project.godot'
            contents = config.read_text(encoding='utf-8')
            config.write_text(contents.replace('run/main_scene="uid://b21hnf84ctx7e"',
                                               'run/main_scene="res://scenes/main.tscn"'), encoding='utf-8')
            godot = next((root / '.local/godot-4.5.1').glob('*console.exe'))
            appdata = root / '.local/godot-appdata'
            appdata.mkdir(exist_ok=True)
            env.update(APPDATA=appdata.as_posix(), LOCALAPPDATA=appdata.as_posix())
            cli = [str(godot), '--path', str(runtime_client)]
            if not (runtime_client / '.godot/imported').is_dir():
                subprocess.run(cli + ['--headless', '--editor', '--import', '--log-file',
                                       (root / '.local/logs/upstream-godot-import.log').as_posix()],
                               env=env, check=True, timeout=120)
            scene_log = root / '.local/logs/upstream-godot-scene.log'
            run_args = ['--headless', '--max-fps', '60', '--quit-after', '120'] if options.godot == 'headless' else []
            subprocess.run(cli + run_args + ['--log-file', scene_log.as_posix()], env=env, check=True)
            if options.godot == 'headless':
                scene_output = scene_log.read_text(encoding='utf-8')
                if '收到NPC状态更新: 3个NPC' not in scene_output:
                    raise AssertionError(f'Godot did not receive all NPC states. See {scene_log}')
                print('PASS: original Godot scene received the three NPC states from FastAPI')
    finally:
        if process.poll() is None:
            process.terminate()
