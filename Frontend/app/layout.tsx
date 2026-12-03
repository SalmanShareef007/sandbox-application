import type { Metadata } from "next";
import { Montserrat } from "next/font/google";
import MsalProviderWrapper from "@/components/auth/MsalProviderWrapper";
import "./globals.css";

const montserrat = Montserrat({
  subsets: ["latin"],
  variable: "--font-montserrat",
});

export const metadata: Metadata = {
  title: "Azure Sandbox",
  description: "Governed Azure sandbox workspace",
};
export const instant = false;

// Runs before paint so the saved theme and customer palette apply without a flash.
const themeScript = `
(function () {
  try {
    var t = localStorage.getItem("theme");
    if (!t) t = "light";
    document.documentElement.setAttribute("data-theme", t);
    var cfg = window.__APP_CONFIG__ || {};
    var c = (cfg.NEXT_PUBLIC_CUSTOMER_NAME || ${JSON.stringify(process.env.NEXT_PUBLIC_CUSTOMER_NAME || "")}).toLowerCase().replace(/[^a-z0-9]/g, "");
    if (c) document.documentElement.setAttribute("data-customer", c);
  } catch (e) {}
})();
`;

export default function RootLayout({
  children,
}: {
  children: React.ReactNode;
}) {
  return (
    <html lang="en" className={montserrat.variable} suppressHydrationWarning>
      <head>
        {/* Must be a blocking script so the config exists before the app code runs. */}
        {/* eslint-disable-next-line @next/next/no-sync-scripts */}
        <script src="/config.js" />
        <script dangerouslySetInnerHTML={{ __html: themeScript }} />
      </head>
      <body>
        <MsalProviderWrapper>{children}</MsalProviderWrapper>
      </body>
    </html>
  );
}