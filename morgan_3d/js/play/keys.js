/** The keys of the view. Whatever is open on top gets them first; what nobody takes is left to the camera. */

const NEXT = [' ', 'Enter', 'ArrowRight'];
/** Keys that alone mean nothing. */
const PLAIN = ['Shift', 'Control', 'Alt', 'Meta'];
/** They work whatever is open. */
const ALWAYS = { KeyN: 'music', KeyK: 'sound' };

/**
 * @param {object} parts
 * @param {() => import('../hud/hud.js').Hud} parts.hud
 * @param {import('./player.js').Player} parts.player
 * @param {() => boolean} parts.isAwake the view is on screen
 * @param {() => boolean} parts.isWatching somebody else plays
 * @param {() => boolean} parts.isShowing the land or a fight is being shown: any key ends it
 * @param {(name: string, value?: any) => void} parts.act grid, map, menu, end, next, leader, orders …
 * @param {AbortSignal} [parts.signal] ends the listening
 */
export function listen({ hud, player, isAwake, isWatching, isShowing, act, signal }) {
  const settings = ({ key }, display) => key === 'Escape' && (display.toggle(), true);
  const talk = ({ key }, conversation) => {
    if (NEXT.includes(key)) conversation.next();
    else if (key === 'Escape') conversation.skip();
    return true;
  };
  const field = ({ key, code, shiftKey }) => {
    if (/^[1-9]$/.test(key)) player.order(player.orders()[+key - 1]?.id);
    else if (/^F[1-8]$/.test(key)) act('leader', +key[1]);
    else if (key === 'Tab') act('next', shiftKey ? -1 : 1);
    else if (key === 'Escape') player.cancel() || act('menu');
    else if (code === 'KeyG') act('grid');
    else if (code === 'KeyM') act('map');
    else if (code === 'KeyE' || key === 'Enter') act('end');
    else if (key === ' ') act('hurry', true);
    else return false;
    return true;
  };
  /** True when the key has done something. */
  const take = (event) => {
    const { conversation, windows, display, parley } = hud();
    if (event.key === ' ' && isWatching()) return event.repeat || act('pause') || true;
    if (event.code === 'KeyT' && isWatching()) return act('talk') || true;
    if (event.key === 'Escape' && parley.isOpen) return act('talk') || true;
    if (event.code in ALWAYS) return act(ALWAYS[event.code]) || true;
    if (isShowing()) return !PLAIN.includes(event.key) && (act('skip'), true);
    if (display.isOpen) return settings(event, display);
    if (windows.isOpen) return windows.key(event.key);
    return conversation.isOpen ? talk(event, conversation) : field(event);
  };
  const down = (event) => {
    if (!isAwake() || !hud() || event.ctrlKey || event.altKey || event.metaKey) return;
    if (event.target.matches?.('input[type=text]')) return; // the player is writing
    if (event.repeat && event.key !== ' ') return;
    if (take(event)) event.preventDefault();
  };
  const up = (event) => event.key === ' ' && act('hurry', false);
  addEventListener('keydown', down, { capture: true, signal });
  addEventListener('keyup', up, { signal });
}
