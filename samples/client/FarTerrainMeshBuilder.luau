--!strict

-- Turns a far-terrain tile (quads, UVs, and a small RGBA image from a worker)
-- into static MeshParts. The image is baked once into a texture that every
-- part of the tile shares.

local AssetService = game:GetService("AssetService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Coordinate = require(Shared:WaitForChild("Coordinate"))
local TerrainModules = Shared:WaitForChild("Terrain")
local FarTerrainTileBuilder = require(
	TerrainModules:WaitForChild("FarTerrainTileBuilder")
)

local FarTerrainMeshBuilder = {}

export type TileData = {
	Quads: buffer,
	QuadCount: number,
	Uvs: buffer,
	Pixels: buffer,
	Width: number,
	Height: number,
}

export type BuildOptions = {
	ShouldContinue: () -> boolean,
}

local QUAD_BYTES = FarTerrainTileBuilder.QUAD_BYTES
local UV_BYTES = FarTerrainTileBuilder.UV_BYTES
-- One mesh holds at most this many quads (two triangles each). Larger tiles
-- become several parts. The engine refused 9,000 quads with "Vertex count
-- above limit" (four positions and four UVs per quad) although that is under
-- the 20,000-triangle limit; 5,090 is the largest mesh known to work.
local MAXIMUM_QUADS_PER_MESH = 6000
-- Main-thread time one build may spend per frame while preparing arrays.
local SLICE_SECONDS = 0.004

local FACE_NORMALS = {
	Vector3.new(0, 1, 0),
	Vector3.new(1, 0, 0),
	Vector3.new(-1, 0, 0),
	Vector3.new(0, 0, 1),
	Vector3.new(0, 0, -1),
}
-- Slot in FACE_NORMALS for each face code, indexed by face + 1: ground top and
-- four walls, canopy top, then four trunk walls.
local NORMAL_SLOT_BY_FACE = { 1, 2, 3, 4, 5, 1, 2, 3, 4, 5 }

-- How rough the far ground is: what the near ground's own roughness map
-- holds for grass, dirt and stone (238 to 248 in 255), so the two take the
-- light the same way. One small grey image, baked once and worn by every tile.
local ROUGHNESS = 245
local roughContent: Content? = nil
local roughFailed = false

local function roughness(): Content?
	if roughContent ~= nil or roughFailed then
		return roughContent
	end
	local image = AssetService:CreateEditableImage({ Size = Vector2.new(4, 4) })
	if not image then
		roughFailed = true
		return nil
	end
	local pixels = buffer.create(4 * 4 * 4)
	for texel = 0, 15 do
		buffer.writeu8(pixels, texel * 4, ROUGHNESS)
		buffer.writeu8(pixels, texel * 4 + 1, ROUGHNESS)
		buffer.writeu8(pixels, texel * 4 + 2, ROUGHNESS)
		buffer.writeu8(pixels, texel * 4 + 3, 255)
	end
	local succeeded, result, content = pcall(function()
		image:WritePixelsBuffer(Vector2.zero, Vector2.new(4, 4), pixels)
		return AssetService:CreateDataModelContentAsync(Content.fromObject(image))
	end)
	image:Destroy()
	if succeeded and result == Enum.CreateContentResult.Success then
		roughContent = content
	else
		roughFailed = true
	end
	return roughContent
end

local function bakeTexture(tile: TileData): Content
	local image = AssetService:CreateEditableImage({
		Size = Vector2.new(tile.Width, tile.Height),
	})
	if not image then
		error("temporary EditableImage memory budget exhausted")
	end
	local succeeded, result, content = pcall(function()
		image:WritePixelsBuffer(
			Vector2.zero,
			Vector2.new(tile.Width, tile.Height),
			tile.Pixels
		)
		return AssetService:CreateDataModelContentAsync(
			Content.fromObject(image)
		)
	end)
	image:Destroy()
	if not succeeded then
		error(result, 0)
	end
	if result ~= Enum.CreateContentResult.Success then
		error(string.format(
			"far-terrain texture bake failed: %s",
			tostring(result)
		))
	end
	return content
end

local function buildPart(
	tile: TileData,
	texture: Content,
	firstQuad: number,
	quadCount: number,
	originX: number,
	originZ: number,
	cells: number,
	cellSize: number,
	heightBlocks: number,
	options: BuildOptions
): MeshPart?
	local editableMesh = AssetService:CreateEditableMesh()
	if not editableMesh then
		error("temporary EditableMesh memory budget exhausted")
	end
	local quads = tile.Quads
	local uvs = tile.Uvs
	local blockSize = Config.BlockSize
	local tileBlocks = cells * cellSize
	local scaleXZ = cellSize * blockSize
	local offsetXZ = -tileBlocks / 2 * blockSize
	local offsetY = -heightBlocks / 2 * blockSize
	-- Trunk walls sit this far inside their cell, as a fraction of the cell.
	local trunkInset = (
		cellSize - math.min(cellSize, FarTerrainTileBuilder.TRUNK_WIDTH_BLOCKS)
	) / 2 / cellSize

	local succeeded, result = xpcall(function(): MeshPart?
		-- Four positions, four UVs, and one quad face per record, added with
		-- the batch APIs: a handful of engine calls per tile.
		local positions = table.create(quadCount * 4)
		local uvValues = table.create(quadCount * 4)
		local faceIndexByQuad = table.create(quadCount)
		local sliceStartedAt = os.clock()
		local function position(cellX: number, y: number, cellZ: number): Vector3
			return Vector3.new(
				cellX * scaleXZ + offsetXZ,
				y * blockSize + offsetY,
				cellZ * scaleXZ + offsetXZ
			)
		end
		for index = 0, quadCount - 1 do
			local offset = (firstQuad + index) * QUAD_BYTES
			local face = buffer.readu8(quads, offset)
			local x0 = buffer.readu8(quads, offset + 2)
			local y0 = buffer.readu8(quads, offset + 3)
			local z0 = buffer.readu8(quads, offset + 4)
			local x1 = buffer.readu8(quads, offset + 5)
			local y1 = buffer.readu8(quads, offset + 6)
			local z1 = buffer.readu8(quads, offset + 7)
			local base = index * 4
			if face == FarTerrainTileBuilder.FACE_TOP
				or face == FarTerrainTileBuilder.FACE_TOP_PATCH
			then
				positions[base + 1] = position(x0, y0, z1)
				positions[base + 2] = position(x1, y0, z1)
				positions[base + 3] = position(x1, y0, z0)
				positions[base + 4] = position(x0, y0, z0)
			elseif face >= FarTerrainTileBuilder.FACE_TRUNK_POSITIVE_X then
				local left = x0 + trunkInset
				local right = x1 - trunkInset
				local near = z0 + trunkInset
				local far = z1 - trunkInset
				if face == FarTerrainTileBuilder.FACE_TRUNK_POSITIVE_X then
					positions[base + 1] = position(right, y0, near)
					positions[base + 2] = position(right, y1, near)
					positions[base + 3] = position(right, y1, far)
					positions[base + 4] = position(right, y0, far)
				elseif face == FarTerrainTileBuilder.FACE_TRUNK_NEGATIVE_X then
					positions[base + 1] = position(left, y0, far)
					positions[base + 2] = position(left, y1, far)
					positions[base + 3] = position(left, y1, near)
					positions[base + 4] = position(left, y0, near)
				elseif face == FarTerrainTileBuilder.FACE_TRUNK_POSITIVE_Z then
					positions[base + 1] = position(left, y0, far)
					positions[base + 2] = position(right, y0, far)
					positions[base + 3] = position(right, y1, far)
					positions[base + 4] = position(left, y1, far)
				else
					positions[base + 1] = position(right, y0, near)
					positions[base + 2] = position(left, y0, near)
					positions[base + 3] = position(left, y1, near)
					positions[base + 4] = position(right, y1, near)
				end
			elseif face == FarTerrainTileBuilder.FACE_POSITIVE_X then
				positions[base + 1] = position(x0, y0, z0)
				positions[base + 2] = position(x0, y1, z0)
				positions[base + 3] = position(x0, y1, z1)
				positions[base + 4] = position(x0, y0, z1)
			elseif face == FarTerrainTileBuilder.FACE_NEGATIVE_X then
				positions[base + 1] = position(x0, y0, z1)
				positions[base + 2] = position(x0, y1, z1)
				positions[base + 3] = position(x0, y1, z0)
				positions[base + 4] = position(x0, y0, z0)
			elseif face == FarTerrainTileBuilder.FACE_POSITIVE_Z then
				positions[base + 1] = position(x0, y0, z0)
				positions[base + 2] = position(x1, y0, z0)
				positions[base + 3] = position(x1, y1, z0)
				positions[base + 4] = position(x0, y1, z0)
			else
				positions[base + 1] = position(x1, y0, z0)
				positions[base + 2] = position(x0, y0, z0)
				positions[base + 3] = position(x0, y1, z0)
				positions[base + 4] = position(x1, y1, z0)
			end
			local uvOffset = (firstQuad + index) * UV_BYTES
			for corner = 0, 3 do
				uvValues[base + corner + 1] = Vector2.new(
					buffer.readf32(uvs, uvOffset + corner * 8),
					buffer.readf32(uvs, uvOffset + corner * 8 + 4)
				)
			end
			faceIndexByQuad[index + 1] = NORMAL_SLOT_BY_FACE[face + 1]
			if index % 128 == 127
				and os.clock() - sliceStartedAt >= SLICE_SECONDS
			then
				task.wait()
				if not options.ShouldContinue() then
					return nil
				end
				sliceStartedAt = os.clock()
			end
		end
		task.wait()
		if not options.ShouldContinue() then
			return nil
		end

		local vertexIds = editableMesh:BatchAdd(Enum.MeshAttribute.Vertex, positions)
		local uvIds = editableMesh:BatchAdd(Enum.MeshAttribute.UV, uvValues)
		local normalIds = editableMesh:BatchAdd(Enum.MeshAttribute.Normal, FACE_NORMALS)
		local normalCorners = table.create(#FACE_NORMALS)
		for slot, normalId in normalIds do
			normalCorners[slot] = { normalId, normalId, normalId, normalId }
		end
		local faces = table.create(quadCount)
		local faceUvs = table.create(quadCount)
		local faceNormals = table.create(quadCount)
		for index = 0, quadCount - 1 do
			local base = index * 4
			faces[index + 1] = {
				vertexIds[base + 1],
				vertexIds[base + 2],
				vertexIds[base + 3],
				vertexIds[base + 4],
			}
			faceUvs[index + 1] = {
				uvIds[base + 1],
				uvIds[base + 2],
				uvIds[base + 3],
				uvIds[base + 4],
			}
			faceNormals[index + 1] = normalCorners[faceIndexByQuad[index + 1]]
		end
		local faceIds = editableMesh:BatchAdd(Enum.MeshAttribute.Face, faces)
		editableMesh:BatchSetFaceAttributes(faceIds, faceNormals)
		editableMesh:BatchSetFaceAttributes(faceIds, faceUvs)

		task.wait()
		if not options.ShouldContinue() then
			return nil
		end
		local bakeResult, staticContent =
			AssetService:CreateDataModelContentAsync(
				Content.fromObject(editableMesh)
			)
		if bakeResult ~= Enum.CreateContentResult.Success then
			error(string.format(
				"far-terrain mesh bake failed: %s",
				tostring(bakeResult)
			))
		end
		editableMesh:Destroy()
		editableMesh = nil :: any
		if not options.ShouldContinue() then
			return nil
		end
		local meshPart = AssetService:CreateMeshPartAsync(staticContent, {
			CollisionFidelity = Enum.CollisionFidelity.Box,
			RenderFidelity = Config.Rendering.TerrainRenderFidelity,
		})
		meshPart.Name = string.format(
			"FarTile_%d_%d_%d",
			tileBlocks,
			originX,
			originZ
		)
		meshPart.Anchored = true
		meshPart.CanCollide = false
		meshPart.CanQuery = false
		meshPart.CanTouch = false
		meshPart.CastShadow = false
		-- Single-sided, so a tile is never seen from below or from inside.
		-- Canopies have no underside (see FarTerrainTileBuilder); when trees
		-- return they need one, or their own double-sided part.
		meshPart.DoubleSided = false
		meshPart.Material = Config.Rendering.TerrainMaterial
		meshPart.Reflectance = Config.Rendering.TerrainReflectance
		meshPart.Color = Color3.new(1, 1, 1)
		-- Worn through a SurfaceAppearance, rough, as the near ground is: the
		-- same colours then come out the same, and it does not shine. If that
		-- cannot be made, the plain texture as before.
		local rough = roughness()
		local worn = rough ~= nil and pcall(function()
			local surface = Instance.new("SurfaceAppearance")
			surface.Name = "FarSurface"
			surface.ColorMapContent = texture
			surface.RoughnessMapContent = rough :: Content
			surface.Parent = meshPart
		end)
		if not worn then
			meshPart.TextureContent = texture
		end
		meshPart.CFrame = CFrame.new(Coordinate.BlockRegionCenterToWorld(
			Vector3.new(originX, 0, originZ),
			Vector3.new(tileBlocks, heightBlocks, tileBlocks),
			blockSize,
			Config.BaseWorldY
		))
		meshPart:SetAttribute("TriangleCount", quadCount * 2)
		meshPart:SetAttribute("CellSizeBlocks", cellSize)
		return meshPart
	end, debug.traceback)

	if editableMesh then
		pcall(function()
			editableMesh:Destroy()
		end)
	end
	if not succeeded then
		error(result, 0)
	end
	return result
end

-- Yields. Returns the tile's parts (empty for a tile with no geometry), or
-- nil if the build was cancelled.
function FarTerrainMeshBuilder.Build(
	tile: TileData,
	originX: number,
	originZ: number,
	cells: number,
	cellSize: number,
	heightBlocks: number,
	options: BuildOptions
): { MeshPart }?
	local parts: { MeshPart } = {}
	if tile.QuadCount <= 0 then
		return parts
	end
	local texture = bakeTexture(tile)
	if not options.ShouldContinue() then
		return nil
	end
	local firstQuad = 0
	while firstQuad < tile.QuadCount do
		local count = math.min(MAXIMUM_QUADS_PER_MESH, tile.QuadCount - firstQuad)
		local succeeded, result = pcall(
			buildPart,
			tile,
			texture,
			firstQuad,
			count,
			originX,
			originZ,
			cells,
			cellSize,
			heightBlocks,
			options
		)
		if not succeeded or result == nil then
			for _, part in parts do
				part:Destroy()
			end
			if not succeeded then
				error(result, 0)
			end
			return nil
		end
		table.insert(parts, result :: MeshPart)
		firstQuad += count
	end
	return parts
end

return table.freeze(FarTerrainMeshBuilder)
