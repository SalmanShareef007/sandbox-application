"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { useEffect, useState } from "react";
import { Plus } from "lucide-react";
import MobileNav from "@/components/layout/MobileNav";
import ProfileMenu from "@/components/layout/ProfileMenu";
import { useRole } from "@/hooks/useRole";
import { runtimeConfig } from "@/lib/runtimeConfig";
const titles: Record<string, string> = {
  "/dashboard": "Dashboard",
  "/requests/new": "New sandbox request",
  "/sandboxes": "Sandboxes",
  "/notifications": "Notifications",
  "/help": "Help & FAQ",
  "/admin": "Admin overview",
  "/admin/approvals": "Approvals",
  "/admin/extensions": "Extension requests",
  "/admin/sandboxes": "All sandboxes",
  "/admin/costs": "Costs",
  "/admin/audit": "Audit log",
};

export default function Topbar() {
  const pathname = usePathname();
  const { isAdmin, ready } = useRole();
  // Read after mount so the server-rendered HTML and the first client render match.
  const [customer, setCustomer] = useState("");
  useEffect(() => { setCustomer(runtimeConfig().customerName); }, []);
  const title =
    titles[pathname] ?? (pathname.startsWith("/sandboxes/") ? "Sandbox details" : "");

  return (
    <header className="sticky top-0 z-10 flex h-16 items-center justify-between border-b border-border bg-surface/95 px-5 backdrop-blur md:px-8">
      <div className="flex items-center gap-3">
        <MobileNav />
        {customer && (
          <span className="rounded-md bg-accent px-3 py-1 text-sm font-bold tracking-wide text-white">{customer}</span>
        )}
        <h1 className="text-lg font-bold text-foreground">{title}</h1>
      </div>

      <div className="flex items-center gap-4">
        {ready && !isAdmin && (
          <Link
            href="/requests/new"
            className="flex items-center gap-2 rounded-md bg-accent px-4 py-2.5 text-sm font-semibold text-white shadow-accent transition hover:bg-accent-dark"
          >
            <Plus size={16} />
            New request
          </Link>
        )}

        <ProfileMenu />
      </div>
    </header>
  );
}