// A canonical text form of a value, standing in for Swift's `Equatable`. Plain TypeScript, because
// ArkTS restricts the reflection this needs.

export function snapshot(value: unknown): string {
  return JSON.stringify(value, (_key: string, item: unknown) => {
    if (item instanceof Map) {
      // Sorted, so two maps built in a different order still match.
      return Array.from(item.entries()).sort((a, b) => JSON.stringify(a[0]) < JSON.stringify(b[0]) ? -1 : 1);
    }
    if (item instanceof Set) {
      return Array.from(item).map((member) => JSON.stringify(member)).sort();
    }
    return item;
  }) ?? 'undefined';
}

/** The class name and contents, for failure messages. */
export function describe(value: object): string {
  return `${value.constructor.name} ${snapshot(value)}`;
}
