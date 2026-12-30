import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { ArrowLeft } from "lucide-react";
import { APP_NAME } from "@/lib/config";
import { elabora } from "@/lib/roles";
import { rolDelUsuario } from "@/lib/auth/roles-server";
import { getDocumento } from "@/services/documentos";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { DisenadorFormulario } from "@/components/disenador-formulario";

export const metadata: Metadata = {
  title: `Diseñar formulario — ${APP_NAME}`,
};

export default async function DisenarFormularioPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  const [rol, doc] = await Promise.all([rolDelUsuario(), getDocumento(id)]);
  if (!doc || doc.tipo !== "formulario_electronico" || !elabora(rol)) {
    notFound();
  }

  return (
    <div className="mx-auto flex max-w-3xl flex-col gap-6">
      <Link
        href="/documentos"
        className="flex items-center gap-1 text-sm text-muted-foreground hover:text-foreground"
      >
        <ArrowLeft className="size-4" />
        Volver a documentos
      </Link>
      <Card>
        <CardHeader>
          <CardTitle className="text-base">Formulario: {doc.nombre}</CardTitle>
          <p className="text-xs text-muted-foreground">
            Define los campos que diligenciará el usuario. Las respuestas se
            guardan en DocuNOVA, no en Drive. Los cambios aplican a lo que se
            diligencie desde ahora; lo ya respondido conserva sus preguntas.
          </p>
        </CardHeader>
        <CardContent>
          <DisenadorFormulario
            documentoId={doc.id}
            campos={doc.campos_formulario}
          />
        </CardContent>
      </Card>
    </div>
  );
}
