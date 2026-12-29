/** Small helpers for what lies flat over the picture. */

export function element(html, className = '') {
  const holder = document.createElement('template');
  holder.innerHTML = html.trim();
  const made = holder.content.firstElementChild;
  if (className) made.className = className;
  return made;
}

export const icon = (name) => `<svg class="icon" viewBox="0 0 24 24"><use href="#i-${name}"/></svg>`;

/** Tells whether what a part shows has changed: nothing is written into the page twice. */
export class Memory {
  #seen = new Map();

  isNew(part, ...values) {
    const now = JSON.stringify(values);
    if (this.#seen.get(part) === now) return false;
    this.#seen.set(part, now);
    return true;
  }
}

/** Calls `act(name, button)` when a button with data-act inside the element is pressed. */
export function buttons(box, act) {
  box.addEventListener('click', (event) => {
    const button = event.target.closest('button[data-act]');
    if (button && !button.disabled) act(button.dataset.act, button);
  });
}
