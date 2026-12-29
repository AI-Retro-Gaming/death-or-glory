/** Asks the card whether anything of a shape is to be seen. The answer comes some pictures later. */
export class Glimpse {
  /** Whether it was seen the last time an answer came. */
  isSeen = true;
  #gl;
  #query;
  #isAsked = false;

  constructor(gl) {
    this.#gl = gl;
    this.#query = gl.createQuery();
  }

  /** @param {() => void} draw draws the shape over what may hide it */
  watch(draw) {
    const gl = this.#gl;
    if (this.#isAsked) this.#listen();
    if (this.#isAsked) return draw();
    gl.beginQuery(gl.ANY_SAMPLES_PASSED_CONSERVATIVE, this.#query);
    draw();
    gl.endQuery(gl.ANY_SAMPLES_PASSED_CONSERVATIVE);
    this.#isAsked = true;
  }

  dispose() {
    this.#gl.deleteQuery(this.#query);
  }

  #listen() {
    const gl = this.#gl;
    if (!gl.getQueryParameter(this.#query, gl.QUERY_RESULT_AVAILABLE)) return;
    this.isSeen = !!gl.getQueryParameter(this.#query, gl.QUERY_RESULT);
    this.#isAsked = false;
  }
}
