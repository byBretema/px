"""add_ask.py <cwd> <answer>... -- <cmd>...: runs cmd on a pty, giving an answer
to each of its questions, in order: text, or keys (down, space), then Enter."""
import os
import pty
import select
import signal
import sys

args = sys.argv[1:]
split = args.index("--")
cwd, *answers = args[:split]
cmd = args[split + 1:]
keys = {"down": b"\x1b[B", "up": b"\x1b[A", "space": b" ", "enter": b""}
pid, fd = pty.fork()
if pid == 0:
    os.chdir(cwd)
    os.environ.setdefault("TERM", "xterm")
    os.execvp(cmd[0], cmd)
out, asked = b"", 0
while True:
    if not select.select([fd], [], [], 30)[0]:  # a question with no answer
        os.kill(pid, signal.SIGKILL)
        sys.exit(f"{out.decode()}\nstill waiting after {asked} answers")
    try:
        data = os.read(fd, 4096)
    except OSError:  # Linux: the other end closed
        break
    if not data:
        break
    out += data
    questions = out.count(b"Enter)") + out.count(b"[Y/n] ") + out.count(b"[y/N] ") + out.count(b"accept> ")
    if asked < min(questions, len(answers)):
        words = answers[asked].split()
        asked += 1
        os.write(fd, b"".join(keys.get(w, w.encode()) for w in words) + b"\n")
print(out.decode())
if asked < len(answers):
    sys.exit(f"{asked} questions, {len(answers)} answers")
sys.exit(os.waitstatus_to_exitcode(os.waitpid(pid, 0)[1]))
