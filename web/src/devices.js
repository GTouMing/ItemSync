export function devicePage(read, now, changed = () => {}) {
  const empty = { group: null, rows: [], phase: 'idle', updated: null };
  const cache = new Map();
  let state = empty;
  let revision = 0;
  function publish(next) { state = next; changed(next); }
  return {
    get state() { return state; },
    conceal() {
      ++revision;
      publish(empty);
    },
    clear() {
      ++revision;
      cache.clear();
      publish(empty);
    },
    async select(group) {
      const request = ++revision;
      const previous = cache.get(group) ?? empty;
      publish({ ...previous, group, phase: 'loading' });
      if (!group) { publish(empty); return; }
      try {
        const rows = await read(group);
        if (request !== revision) return;
        const next = { group, rows, phase: 'ready', updated: now() };
        cache.set(group, next);
        publish(next);
      } catch (error) {
        if (request !== revision) return;
        if (error.code === 'deleted') {
          cache.delete(group);
          publish({ ...empty, group, phase: 'deleted' });
          return;
        }
        if (error.code !== 'unavailable') throw error;
        publish({ ...previous, group, phase: previous.updated === null ? 'failed' : 'stale' });
      }
    }
  };
}
