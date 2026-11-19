"""Run both local services until the Windows launcher signals shutdown."""
import sys
import time

from smoke import ROOT, running


def main():
    game_port, mock_port = map(int, sys.argv[1:3])
    database_name = sys.argv[3] if len(sys.argv) == 4 else 'local.sqlite3'
    stop_file = ROOT / '.local/logs/game-stop'
    stop_file.unlink(missing_ok=True)
    agent = [sys.executable, '-B', str(ROOT / 'agent/rpc_server.py'), '--port', str(mock_port)]
    server = [str(ROOT / 'build/server/zhongnan_server'), str(game_port), str(mock_port),
              str(ROOT / 'build' / database_name)]
    try:
        with running(agent) as mock:
            if mock.stdout.readline().strip() != str(mock_port):
                raise RuntimeError('Mock could not bind its local port')
            with running(server) as game:
                if not game.stdout.readline().startswith('Game smoke server on '):
                    raise RuntimeError('C++ server could not bind its local port')
                print('READY', flush=True)
                while not stop_file.exists() and game.poll() is None and mock.poll() is None:
                    time.sleep(0.2)
                if not stop_file.exists():
                    raise RuntimeError('A local service stopped unexpectedly')
    finally:
        stop_file.unlink(missing_ok=True)


if __name__ == '__main__':
    main()
