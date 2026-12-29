/** The time of what is shown: it can run faster, stand still, and be thrown away with all that waits in it. */
export class Clock {
  /** How much faster everything goes: chosen by the player, and while a click hurries things on. */
  rate = 1;
  hurried = false;
  #now = 0;
  #tasks = [];

  /** How much faster than normal the time goes at this moment. */
  get pace() {
    return this.rate * (this.hurried ? 4 : 1);
  }

  get now() {
    return this.#now;
  }

  wait(seconds) {
    return this.until(() => false, seconds);
  }

  /** Resolves when `done` says so, at the latest after `most` seconds. */
  until(done, most = 30) {
    return new Promise((resolve) => this.#tasks.push({ due: this.#now + most, done, resolve }));
  }

  /** Returns how much time has passed for what moves. */
  tick(seconds) {
    const passed = seconds * this.pace;
    this.#now += passed;
    const over = this.#tasks.filter((task) => this.#now >= task.due || task.done());
    this.#tasks = this.#tasks.filter((task) => !over.includes(task));
    over.forEach((task) => task.resolve());
    return passed;
  }

  /** Whoever waits goes on at once. */
  finish() {
    this.#tasks.splice(0).forEach((task) => task.resolve());
  }
}
