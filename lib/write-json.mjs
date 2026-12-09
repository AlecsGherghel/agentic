// A rename in the same folder is atomic, so a crash or a second writer never
// leaves a truncated file. A truncated settings.json silently turns off every hook.
// A symlinked file (dotfiles) keeps its link: the write goes to the link's target.
import { writeFileSync, existsSync, mkdirSync, realpathSync, readlinkSync, renameSync, rmSync, statSync, openSync, fsyncSync, closeSync } from 'node:fs';
import { dirname, resolve } from 'node:path';

export function writeJson(file, obj) {
  let target = file;
  try { target = realpathSync(file); } catch {
    try { target = resolve(dirname(file), readlinkSync(file)); } catch {}   // a dangling link: write its target
  }
  mkdirSync(dirname(target), { recursive: true });
  const tmp = `${target}.${process.pid}.tmp`;
  const mode = existsSync(target) ? statSync(target).mode & 0o7777 : 0o644;
  try {
    const fd = openSync(tmp, 'w', mode);
    try { writeFileSync(fd, JSON.stringify(obj, null, 2) + '\n'); fsyncSync(fd); } finally { closeSync(fd); }
    renameSync(tmp, target);
  } catch (e) { rmSync(tmp, { force: true }); throw e; }
}
