import type { Metadata } from "next";
import Link from "next/link";
import { APP_NAME } from "@/lib/config";
import { creaRegistros, gestionaUsuarios } from "@/lib/roles";
import { rolDelUsuario } from "@/lib/auth/roles-server";
import { listOficinas } from "@/services/oficinas";
import { listUnidades } from "@/services/unidades";
import { getPerfilActual } from "@/services/perfiles";
import { listRegistrosPorOficina } from "@/services/registros";
import type { Unidad } from "@/lib/tipos";
import { FiltroDependencia } from "@/components/filtro-dependencia";
import { TablaRegistros } from "@/components/tabla-registros";

export const metadata: Metadata = {
  title: `Registros — ${APP_NAME}`,
};

export default async function RegistrosPage({
  searchParams,
}: {
  searchParams: Promise<{ oficina?: string }>;
}) {
  const { oficina } = await searchParams;
  const [rol, perfil, oficinas, unidades] = await Promise.all([
    rolDelUsuario(),
    getPerfilActual(),
    listOficinas(),
    listUnidades(),
  ]);
  const puedeRegistrar = creaRegistros(rol);

  // Mismo criterio de proceso propio que Documentos/Consulta.
  const puedeVerTodo = gestionaUsuarios(rol) || rol === "administrador";
  const procesoUsuario = perfil?.unidad_id ?? null;

  const oficinasVisibles = puedeVerTodo
    ? oficinas
    : procesoUsuario
      ? oficinas.filter((o) => o.unidad_id === procesoUsuario)
      : [];

  const unidadesVisibles: Unidad[] = (() => {
    if (puedeVerTodo || !procesoUsuario) return unidades;
    const porId = new Map(unidades.map((u) => [u.id, u] as const));
    const proceso = porId.get(procesoUsuario);
    const macro = proceso?.padre_id ? porId.get(proceso.padre_id) : undefined;
    const eje = macro?.padre_id ? porId.get(macro.padre_id) : undefined;
    return [eje, macro, proceso].filter((u): u is Unidad => Boolean(u));
  })();

  const oficinaId =
    oficina && oficinasVisibles.some((o) => o.id === oficina) ? oficina : null;

  const registros = oficinaId ? await listRegistrosPorOficina(oficinaId) : [];

  return (
    <div className="mx-auto flex max-w-5xl flex-col gap-6">
      <FiltroDependencia
        unidades={unidadesVisibles}
        oficinas={oficinasVisibles}
        oficinaActual={oficinaId}
        basePath="/registros"
      />

      {!puedeVerTodo && !procesoUsuario ? (
        <p className="text-sm text-muted-foreground">
          Aún no tienes un proceso asignado. Solicita a un administrador que te
          asocie a un proceso para poder ver y crear registros.
        </p>
      ) : !oficinaId ? (
        <p className="text-sm text-muted-foreground">
          Elige una dependencia para ver sus registros.
        </p>
      ) : (
        <>
          {puedeRegistrar && (
            <p className="text-sm text-muted-foreground">
              Para adjuntar o diligenciar un documento, ve a{" "}
              <Link
                href={`/documentos?oficina=${oficinaId}`}
                className="text-primary hover:underline"
              >
                Documentos
              </Link>
              .
            </p>
          )}

          {/* Tabla de registros con búsqueda */}
          <TablaRegistros registros={registros} puedeActuar={puedeRegistrar} />
        </>
      )}
    </div>
  );
}
