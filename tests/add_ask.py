"""add_ask.py <cwd> <answer> <cmd>...: runs cmd on a pty, giving answer to its question."""
import os
import pty
import sys

cwd, answer, *cmd = sys.argv[1:]
pid, fd = pty.fork()
if pid == 0:
    os.chdir(cwd)
    os.execvp(cmd[0], cmd)
out, asked = b"", False
while True:
    try:
        data = os.read(fd, 4096)
    except OSError:  # Linux: the other end closed
        break
    if not data:
        break
    out += data
    if not asked and out.endswith((b"> ", b"[Y/n] ")):
        asked = True
        os.write(fd, answer.encode() + b"\n")
print(out.decode())
sys.exit(os.waitstatus_to_exitcode(os.waitpid(pid, 0)[1]))
