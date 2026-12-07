import { z } from "zod";

/** "demo" = donnees d'exemple, renvoyees quand le service n'est pas configure. L'interface doit le signaler. */
export const DataSourceSchema = z.enum(["live", "demo"]);
export type DataSource = z.infer<typeof DataSourceSchema>;

export const HexColorSchema = z.string().regex(/^#[0-9a-fA-F]{6}$/);
export const IsoDateTimeSchema = z.string().min(1);

export type ApiErrorBody = { error: { code: string; message: string } };
export const OkSchema = z.object({ ok: z.literal(true) });
export type Ok = z.infer<typeof OkSchema>;
