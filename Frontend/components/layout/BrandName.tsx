"use client";

import { useEffect, useState } from "react";
import { runtimeConfig } from "@/lib/runtimeConfig";

/** "HARRIS Sandbox" when a customer name is configured, otherwise "Azure Sandbox". */
export default function BrandName() {
  // Read after mount so the server-rendered HTML and the first client render match.
  const [customer, setCustomer] = useState("");
  useEffect(() => { setCustomer(runtimeConfig().customerName.trim().replace(/\s+/g, " ").toUpperCase()); }, []);
  return <>{customer ? `${customer.toUpperCase()} SANDBOX` : "AZURE SANDBOX"}</>;
}
