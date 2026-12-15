// Magic UI's NumberTicker, said in French, still for those who ask the system for less motion.
import { useEffect, useRef, type ComponentPropsWithoutRef } from "react"
import { useInView, useMotionValue, useReducedMotion, useSpring } from "motion/react"

import { cn } from "@/lib/utils"

interface NumberTickerProps extends ComponentPropsWithoutRef<"span"> {
  value: number
  startValue?: number
  direction?: "up" | "down"
  delay?: number
  decimalPlaces?: number
}

const said = (value: number, decimalPlaces: number) =>
  new Intl.NumberFormat("fr-FR", {
    minimumFractionDigits: decimalPlaces,
    maximumFractionDigits: decimalPlaces,
  }).format(Number(value.toFixed(decimalPlaces)))

export function NumberTicker({
  value,
  startValue = 0,
  direction = "up",
  delay = 0,
  className,
  decimalPlaces = 0,
  ...props
}: NumberTickerProps) {
  const ref = useRef<HTMLSpanElement>(null)
  // Sans mouvement demandé, ou dans un onglet caché (rien n'y est dessiné) : le nombre tout de suite.
  const still = useReducedMotion() || document.hidden
  const motionValue = useMotionValue(direction === "down" ? value : startValue)
  const springValue = useSpring(motionValue, {
    damping: 60,
    stiffness: 100,
  })
  const isInView = useInView(ref, { once: true, margin: "0px" })

  useEffect(() => {
    if (still) {
      if (ref.current) ref.current.textContent = said(value, decimalPlaces)
      return
    }
    let timer: ReturnType<typeof setTimeout> | null = null

    if (isInView) {
      timer = setTimeout(() => {
        motionValue.set(direction === "down" ? startValue : value)
      }, delay * 1000)
    }

    return () => {
      if (timer !== null) {
        clearTimeout(timer)
      }
    }
  }, [motionValue, isInView, delay, value, direction, startValue, still, decimalPlaces])

  useEffect(
    () =>
      springValue.on("change", (latest) => {
        if (ref.current && !still) {
          ref.current.textContent = said(latest, decimalPlaces)
        }
      }),
    [springValue, decimalPlaces, still]
  )

  return (
    <span
      ref={ref}
      data-figure
      className={cn("inline-block tabular-nums", className)}
      {...props}
    >
      {said(still ? value : startValue, decimalPlaces)}
    </span>
  )
}
