import type { ReactNode } from 'react';
import type { IconName } from '../game/tools.js';

const PATHS: Record<IconName, ReactNode> = {
  cursor: <path d="M5 3l14 9-6 1.6L10 20 5 3z" />,
  hand: (
    <>
      <path d="M8 12V5.5a1.5 1.5 0 0 1 3 0V11" />
      <path d="M11 10V4.5a1.5 1.5 0 0 1 3 0V11" />
      <path d="M14 10V6a1.5 1.5 0 0 1 3 0v7" />
      <path d="M17 10.5V9a1.5 1.5 0 0 1 3 0v5.5c0 3.6-2.4 6.5-6 6.5h-1.4c-2 0-3.4-1-4.4-2.7L5 13.5a1.6 1.6 0 0 1 2.7-1.7L9 13.4" />
    </>
  ),
  food: (
    <>
      <path d="M5 10c0-3 2.6-5 7-5s7 2 7 5" />
      <path d="M5 10h14v1.5a5 5 0 0 1-5 5H10a5 5 0 0 1-5-5V10z" />
      <path d="M9 16.5V19M15 16.5V19" />
    </>
  ),
  wood: (
    <>
      <path d="M4 16l7-10 4 3-7 10z" />
      <path d="M11 19l7-10 3 2-6 9z" />
    </>
  ),
  stone: <path d="M4 14l3-7 7-3 6 5-2 8-8 2-6-5z" />,
  soul: (
    <>
      <circle cx="12" cy="8" r="3" />
      <path d="M6 20c0-3.3 2.7-6 6-6s6 2.7 6 6" />
      <path d="M19 3l.6 1.4L21 5l-1.4.6L19 7l-.6-1.4L17 5l1.4-.6z" />
    </>
  ),
  house: (
    <>
      <path d="M4 11l8-7 8 7" />
      <path d="M6 10v9h12v-9" />
      <path d="M10 19v-5h4v5" />
    </>
  ),
  farm: (
    <>
      <path d="M4 7h16M4 12h16M4 17h16" />
      <path d="M8 7v13M16 7v13" />
    </>
  ),
  market: (
    <>
      <path d="M4 9l2-5h12l2 5" />
      <path d="M4 9h16v10H4z" />
      <path d="M8 9v4M12 9v4M16 9v4" />
    </>
  ),
  shrine: (
    <>
      <path d="M4 6h16M6 6v3h12V6" />
      <path d="M8 9v9M16 9v9M5 18h14" />
      <path d="M12 12v4" />
    </>
  ),
  tree: (
    <>
      <path d="M12 3l5 7h-3l4 6H6l4-6H7l5-7z" />
      <path d="M12 16v5" />
    </>
  ),
  road: (
    <>
      <path d="M8 21L10 3M16 21L14 3" />
      <path d="M12 6v3M12 12v3M12 18v2" />
    </>
  ),
  fertility: (
    <>
      <path d="M12 21V9" />
      <path d="M12 13c-4 0-6-2-6-6 4 0 6 2 6 6z" />
      <path d="M12 10c0-4 2-6 6-6 0 4-2 6-6 6z" />
    </>
  ),
  bless: (
    <>
      <circle cx="12" cy="12" r="4" />
      <path d="M12 2v3M12 19v3M2 12h3M19 12h3M5 5l2 2M17 17l2 2M19 5l-2 2M7 17l-2 2" />
    </>
  ),
  curse: <path d="M20 14.5A8 8 0 0 1 9.5 4 8.5 8.5 0 1 0 20 14.5z" />,
  rain: (
    <>
      <path d="M6 14a4 4 0 1 1 1-7.9A5 5 0 0 1 17 8a3.5 3.5 0 0 1 .5 7" />
      <path d="M8 17l-1 3M12 17l-1 3M16 17l-1 3" />
    </>
  ),
  drought: (
    <>
      <circle cx="12" cy="9" r="3.5" />
      <path d="M12 2v2M12 14v2M4 9h2M18 9h2M6 3l1.5 1.5M16.5 13.5L18 15M18 3l-1.5 1.5M7.5 13.5L6 15" />
      <path d="M3 21h18M7 21c1-2 2-2 3 0M14 21c1-2 2-2 3 0" />
    </>
  ),
  sun: (
    <>
      <circle cx="12" cy="12" r="4" />
      <path d="M12 2v2M12 20v2M2 12h2M20 12h2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M19.1 4.9l-1.4 1.4M6.3 17.7l-1.4 1.4" />
    </>
  ),
  fire: (
    <>
      <path d="M12 21c-4 0-6-2.4-6-5.5 0-3.6 3-4.6 2.4-8.5 3 1 4 3.2 3.6 5.2 1.4-.5 2.3-1.8 2.4-3.7 2.2 1.7 3.6 4 3.6 7 0 3.1-2 5.5-6 5.5z" />
      <path d="M12 21c-1.7 0-2.6-1-2.6-2.3 0-1.6 1.4-2 1-3.7 1.4.5 2 1.5 2 2.5.6-.2 1-.8 1-1.8 1.2.8 1.8 1.8 1.8 3 0 1.3-1 2.3-3.2 2.3z" />
    </>
  ),
  mind: (
    <>
      <path d="M9 4a3 3 0 0 0-3 3 3 3 0 0 0-2 5.2A3 3 0 0 0 7 17a3 3 0 0 0 5 1.6V5.8A3 3 0 0 0 9 4z" />
      <path d="M15 4a3 3 0 0 1 3 3 3 3 0 0 1 2 5.2A3 3 0 0 1 17 17a3 3 0 0 1-5 1.6V5.8A3 3 0 0 1 15 4z" />
    </>
  ),
  heart: <path d="M12 20s-7-4.4-7-9a4 4 0 0 1 7-2.6A4 4 0 0 1 19 11c0 4.6-7 9-7 9z" />,
  message: (
    <>
      <path d="M4 5h16v11H9l-5 4V5z" />
      <path d="M8 9h8M8 12h5" />
    </>
  ),
  prayer: (
    <>
      <path d="M7 21c0-4 2-7 5-7s5 3 5 7" />
      <path d="M9 14l-2-7M15 14l2-7M8 7l2 7M16 7l-2 7" />
    </>
  ),
  settings: (
    <>
      <circle cx="12" cy="12" r="3" />
      <path d="M12 2v3M12 19v3M2 12h3M19 12h3M4.9 4.9l2.1 2.1M17 17l2.1 2.1M19.1 4.9L17 7M7 17l-2.1 2.1" />
    </>
  ),
  save: (
    <>
      <path d="M5 3h12l3 3v15H5z" />
      <path d="M8 3v6h8V3M8 21v-7h8v7" />
    </>
  ),
  help: (
    <>
      <circle cx="12" cy="12" r="9" />
      <path d="M9.5 9a2.5 2.5 0 1 1 4 2c-.9.7-1.5 1.2-1.5 2.5" />
      <path d="M12 17h.01" />
    </>
  ),
  pause: <path d="M8 5v14M16 5v14" />,
  play: <path d="M7 4l13 8-13 8V4z" />,
  speed: <path d="M4 12a8 8 0 0 1 16 0M12 12l4-4" />,
  close: <path d="M5 5l14 14M19 5L5 19" />,
  trash: (
    <>
      <path d="M4 7h16M9 7V4h6v3M6 7l1 14h10l1-14" />
      <path d="M10 11v6M14 11v6" />
    </>
  ),
  check: <path d="M4 12l5 5L20 6" />,
  warning: (
    <>
      <path d="M12 3l9 17H3L12 3z" />
      <path d="M12 9v5M12 17h.01" />
    </>
  ),
  spark: (
    <>
      <path d="M12 2l2.2 7.8L22 12l-7.8 2.2L12 22l-2.2-7.8L2 12l7.8-2.2z" />
    </>
  ),
  chevron: <path d="M9 5l7 7-7 7" />
};

export function Icon({
  name,
  size = 18,
  className
}: {
  name: IconName;
  size?: number;
  className?: string;
}) {
  return (
    <svg
      className={className}
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth={1.6}
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden="true"
    >
      {PATHS[name]}
    </svg>
  );
}
