export interface HeapEntry {
  priority: number;
  secondary: number;
  order: number;
  value: number;
}

/**
 * Small deterministic binary min-heap. Ties are broken by `secondary` and
 * insertion order so pathfinding never depends on engine internals.
 */
export class MinHeap {
  private readonly items: HeapEntry[] = [];
  private counter = 0;

  get size(): number {
    return this.items.length;
  }

  push(priority: number, secondary: number, value: number): void {
    this.items.push({ priority, secondary, order: this.counter++, value });
    this.bubbleUp(this.items.length - 1);
  }

  pop(): HeapEntry | undefined {
    if (this.items.length === 0) return undefined;
    const top = this.items[0];
    const last = this.items.pop();
    if (last && this.items.length > 0) {
      this.items[0] = last;
      this.bubbleDown(0);
    }
    return top;
  }

  private less(a: HeapEntry, b: HeapEntry): boolean {
    if (a.priority !== b.priority) return a.priority < b.priority;
    if (a.secondary !== b.secondary) return a.secondary < b.secondary;
    return a.order < b.order;
  }

  private bubbleUp(index: number): void {
    let current = index;
    while (current > 0) {
      const parent = (current - 1) >> 1;
      if (!this.less(this.items[current], this.items[parent])) break;
      [this.items[current], this.items[parent]] = [this.items[parent], this.items[current]];
      current = parent;
    }
  }

  private bubbleDown(index: number): void {
    let current = index;
    const length = this.items.length;
    for (;;) {
      const left = current * 2 + 1;
      const right = left + 1;
      let smallest = current;
      if (left < length && this.less(this.items[left], this.items[smallest])) smallest = left;
      if (right < length && this.less(this.items[right], this.items[smallest])) smallest = right;
      if (smallest === current) break;
      [this.items[current], this.items[smallest]] = [this.items[smallest], this.items[current]];
      current = smallest;
    }
  }
}
