import { driveConfigurado } from "@/lib/drive";

/** La ventanilla virtual necesita la clave de servicio y el Drive institucional. */
export function ventanillaDisponible(): boolean {
  return Boolean(process.env.SUPABASE_SERVICE_ROLE_KEY) && driveConfigurado();
}
