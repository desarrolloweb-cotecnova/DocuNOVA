import Link from "next/link";
import { ArrowLeft } from "lucide-react";

export function Volver({ href }: { href: string }) {
  return (
    <Link
      href={href}
      className="flex items-center gap-1.5 text-sm text-muted-foreground hover:text-foreground"
    >
      <ArrowLeft className="size-4" />
      Volver
    </Link>
  );
}
