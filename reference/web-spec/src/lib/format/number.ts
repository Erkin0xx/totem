const NBSP = " ";

/** "9°", "-2°" */
export function formatTemperature(celsius: number): string {
  const rounded = Math.round(celsius);
  return `${Object.is(rounded, -0) ? 0 : rounded}°`;
}

/** "70 %" avec une espace insecable. */
export function formatPercent(value: number): string {
  return `${Math.round(value)}${NBSP}%`;
}
