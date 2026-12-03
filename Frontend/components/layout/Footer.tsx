"use client";

/** Shown for every customer. */
export default function Footer() {
  return (
    <footer className="border-t border-border px-5 py-4 text-center text-xs text-muted md:px-8">
      Powered by <span className="font-semibold text-foreground">Saints and Masters</span>
      <span className="mx-2" aria-hidden="true">|</span>
      &copy; {new Date().getFullYear()} Saints and Masters. All rights reserved.
    </footer>
  );
}
