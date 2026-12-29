// pace.js: chooses the share of the screen's points that is drawn, so that the wanted number of pictures per
// second holds
const IN_FLIGHT = 3;
const STEPS = [1, 0.92, 0.85, 0.78, 0.71, 0.65, 0.59, 0.53, 0.47, 0.4];
const EVERY = 3; //        one picture in so many is timed on the card
const LOOK = 0.25; //       seconds between two decisions
/** Decisions: slow pictures before it gets coarser, even ones before it gets finer; a new try that fails at once rests. */
const SLOW = 2,
  CALM = 12,
  SOON = 20,
  REST = 240;
/** So many of the last times of the card count, at least so many: a single slow picture says nothing. */
const TIMES = 5,
  LEAST = 3;
/**
 * Shares of the time there is for a picture; the page and what lies over it need the rest. A card that needs less than
 * the first is not to blame when pictures are late, and a coarser one is chosen to take no more; a finer one may take
 * no more than the second.
 */
const FITS = 0.62,
  FINER = 0.56;
/** What the card needs at a share, of its time for all points: about two thirds grow with the number of points. */
const weight = (step) => 0.35 + 0.65 * STEPS[step] ** 2;

/** Measure submitted frames and adjust internal resolution with hysteresis. */
export class Pace {
  constructor(gl) {
    this.gl = gl;
    this.timer = gl.getExtension('EXT_disjoint_timer_query_webgl2');
    this.fences = [];
    this.open = null; //     the query of the picture being drawn
    this.waiting = []; //    queries whose result is not there yet
    this.count = 0;
    this.fps = 0;
    this.reset();
  }

  dispose() {
    this.end();
    for (const q of this.waiting) this.gl.deleteQuery(q);
    this.waiting.length = 0;
    for (const f of this.fences) this.gl.deleteSync(f);
    this.fences.length = 0;
  }
  reset() {
    this.dispose();
    this.fps = 0;
    this.step = 0;
    this.best = 0; //        the most pictures per second so far, a hint at what the screen can show
    this.forget();
    this.frames = this.time = this.slow = this.calm = 0;
    this.finer = REST; //    decisions since it last got finer
    this.rest = 0; //        decisions without a new try
  }

  /** Nothing is known about the card. */
  forget() {
    this.times = [];
    this.card = 0; // milliseconds it needs for a picture
  }

  get share() {
    return STEPS[this.step];
  }

  // An uncapped display can queue tens of late frames before a driver forces a blocking flush.
  available() {
    const { gl, fences } = this;
    while (fences.length) {
      if (gl.clientWaitSync(fences[0], 0, 0) === gl.TIMEOUT_EXPIRED) break;
      gl.deleteSync(fences.shift());
    }
    return fences.length < IN_FLIGHT;
  }

  submitted() {
    const { gl, fences } = this;
    const fence = gl.fenceSync(gl.SYNC_GPU_COMMANDS_COMPLETE, 0);
    if (fence) fences.push(fence);
    if (fences.length > IN_FLIGHT) gl.deleteSync(fences.shift());
  }

  begin() {
    if (!this.timer || this.count++ % EVERY || this.waiting.length > 2) return;
    this.open = this.gl.createQuery();
    this.gl.beginQuery(this.timer.TIME_ELAPSED_EXT, this.open);
  }

  end() {
    if (!this.open) return;
    this.gl.endQuery(this.timer.TIME_ELAPSED_EXT);
    this.waiting.push(this.open);
    this.open = null;
  }

  read() {
    const { gl, timer } = this;
    while (this.waiting.length && gl.getQueryParameter(this.waiting[0], gl.QUERY_RESULT_AVAILABLE)) {
      const q = this.waiting.shift(),
        ms = gl.getQueryParameter(q, gl.QUERY_RESULT) / 1e6;
      gl.deleteQuery(q);
      if (!gl.getParameter(timer.GPU_DISJOINT_EXT)) this.times.push(ms);
    }
    this.times.splice(0, this.times.length - TIMES);
    if (this.times.length >= LEAST) this.card = [...this.times].sort((a, b) => a - b)[this.times.length >> 1];
  }

  // after every picture; true when another share has been chosen. rate: pictures per second to keep, 0 = leave
  // the share alone
  tick(seconds, rate) {
    this.frames++;
    if (seconds < 1) this.time += seconds;
    if (this.time < LOOK) return false;
    this.fps = this.frames / this.time;
    this.frames = this.time = 0;
    if (this.timer) this.read();
    if (!rate) return false;
    this.best = Math.max(this.best * 0.998, this.fps);
    const was = this.step;
    this.step = this.choose(this.timer ? rate : Math.min(rate, Math.max(this.best * 0.97, 58)));
    if (this.step !== was) {
      this.forget();
      this.slow = this.calm = 0;
    }
    return this.step !== was;
  }

  /** The first step from this one on at which a picture like the last ones takes the card no longer than this. */
  fitting(step, milliseconds) {
    const whole = this.card / weight(this.step);
    while (step < STEPS.length - 1 && whole * weight(step) > milliseconds) step++;
    return step;
  }

  choose(rate) {
    const budget = 1000 / rate;
    this.finer++;
    this.rest--;
    const isToBlame = !this.timer || this.card > budget * FITS;
    if (this.fps < rate * 0.92 && isToBlame) {
      this.calm = 0;
      if (++this.slow < SLOW || this.step === STEPS.length - 1) return this.step;
      if (this.finer < SOON) this.rest = REST;
      return this.fitting(this.step + 1, budget * FITS);
    }
    this.slow = 0;
    if (!this.step || ++this.calm < CALM || this.rest > 0) return this.step;
    const step = this.timer ? this.fitting(0, budget * FINER) : this.step - 1;
    if (step >= this.step) return this.step;
    this.finer = 0;
    return step;
  }
}
