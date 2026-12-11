ALTER TABLE "routes" ADD COLUMN "name" TEXT, ADD COLUMN "geometry_hash" TEXT;
CREATE UNIQUE INDEX "routes_user_id_geometry_hash_key" ON "routes"("user_id", "geometry_hash");
