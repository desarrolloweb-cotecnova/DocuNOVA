import Link from "next/link";
import { Button } from "@/components/ui/button";

export default function NoEncontrada() {
  return (
    <div className="flex flex-1 flex-col items-center justify-center gap-3 p-8 text-center">
      <h2 className="text-lg font-semibold">Página no encontrada</h2>
      <p className="text-sm text-muted-foreground">
        El enlace no existe o no tienes acceso a este contenido.
      </p>
      <Button asChild>
        <Link href="/dashboard">Ir al panel</Link>
      </Button>
    </div>
  );
}
