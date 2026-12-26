"use client";

import { useEffect } from "react";
import { AlertCircle } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Card, CardContent } from "@/components/ui/card";

/**
 * Pantalla de error de las rutas privadas. Las acciones de formulario lanzan
 * sus errores y, sin este límite, tumbarían la página completa. En producción
 * Next oculta el mensaje original, por eso se listan las causas habituales.
 */
export default function ErrorApp({
  error,
}: {
  error: Error & { digest?: string };
}) {
  useEffect(() => {
    console.error(error);
  }, [error]);

  return (
    <Card className="mx-auto max-w-xl" role="alert">
      <CardContent className="flex flex-col items-start gap-3">
        <p className="flex items-center gap-2 font-semibold">
          <AlertCircle className="size-5 text-destructive" />
          No se pudo completar la operación
        </p>
        <p className="text-sm text-muted-foreground">
          Lo más común es que el código ya exista, que el elemento tenga
          información asociada y no se pueda eliminar, o que tu rol no tenga
          permiso. Vuelve a la página y revisa los datos.
        </p>
        {error.digest && (
          <p className="text-xs text-muted-foreground">
            Referencia para soporte: {error.digest}
          </p>
        )}
        <Button onClick={() => window.location.reload()}>
          Volver a la página
        </Button>
      </CardContent>
    </Card>
  );
}
