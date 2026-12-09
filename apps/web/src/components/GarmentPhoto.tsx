"use client";

import { useState } from "react";
import type { Item } from "@/lib/types";

export function GarmentPhoto({ item, alt, className }: { item: Pick<Item, "imageUrl" | "dominantColor" | "name">; alt?: string; className: string }) {
  const [loaded, setLoaded] = useState(false);
  return (
    <span className="relative block overflow-hidden" style={{ backgroundColor: item.dominantColor ?? undefined }}>
      {/* eslint-disable-next-line @next/next/no-img-element -- image URLs come from the API/Cloudinary */}
      <img
        src={item.imageUrl}
        alt={alt ?? item.name}
        loading="lazy"
        onLoad={() => setLoaded(true)}
        className={`${className} transition-opacity duration-300 ${loaded ? "opacity-100" : "opacity-0"}`}
      />
      {!loaded && <span aria-hidden className="absolute inset-0" style={{ backgroundColor: item.dominantColor ?? "var(--color-subtle)" }} />}
      <span aria-hidden className="pointer-events-none absolute inset-x-0 bottom-0 h-1/3 bg-gradient-to-t from-black/60 to-transparent" />
    </span>
  );
}
