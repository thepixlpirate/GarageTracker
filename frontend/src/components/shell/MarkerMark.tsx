/**
 * The GarageTracker app icon (map pin with the car and garage roof), the
 * same picture as the iPhone app. Decorative: callers give the accessible name.
 */
export default function MarkerMark({ size = 36, className = '' }: { size?: number; className?: string }) {
  return (
    <img
      src="/icon-192.png"
      alt=""
      aria-hidden="true"
      width={size}
      height={size}
      className={className}
      draggable={false}
    />
  )
}
