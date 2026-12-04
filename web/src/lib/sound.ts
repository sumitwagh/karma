import { getDB } from './store';

export type Sound = 'check' | 'uncheck' | 'success' | 'chime' | 'tap' | 'drop';

let ctx: AudioContext | null = null;
function audio(): AudioContext | null {
  try {
    ctx ??= new AudioContext();
    if (ctx.state === 'suspended') void ctx.resume();
    return ctx;
  } catch { return null; }
}

/** One soft sine note with a quick attack and a gentle exponential tail. */
function note(c: AudioContext, freq: number, at: number, dur: number, gain = 0.12, type: OscillatorType = 'sine') {
  const o = c.createOscillator();
  const g = c.createGain();
  o.type = type;
  o.frequency.setValueAtTime(freq, c.currentTime + at);
  g.gain.setValueAtTime(0.0001, c.currentTime + at);
  g.gain.exponentialRampToValueAtTime(gain, c.currentTime + at + 0.012);
  g.gain.exponentialRampToValueAtTime(0.0001, c.currentTime + at + dur);
  o.connect(g).connect(c.destination);
  o.start(c.currentTime + at);
  o.stop(c.currentTime + at + dur + 0.05);
}

export function play(s: Sound, force = false) {
  if (!force && !getDB().settings.sound) return;
  const c = audio();
  if (!c) return;
  switch (s) {
    case 'check': note(c, 880, 0, 0.16, 0.10); note(c, 1318.5, 0.06, 0.22, 0.08); break;
    case 'uncheck': note(c, 660, 0, 0.12, 0.06); break;
    case 'tap': note(c, 1046.5, 0, 0.08, 0.05); break;
    case 'drop': note(c, 523.25, 0, 0.1, 0.06, 'triangle'); break;
    case 'success': [523.25, 659.25, 783.99, 1046.5].forEach((f, i) => note(c, f, i * 0.08, 0.5, 0.08)); break;
    case 'chime': [783.99, 1174.66, 1567.98].forEach((f, i) => note(c, f, i * 0.14, 0.9, 0.07)); break;
  }
}
