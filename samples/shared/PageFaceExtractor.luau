--!strict

local MaterialPalette = require(script.Parent:WaitForChild("MaterialPalette"))

local PageFaceExtractor = {}
local TRANSPARENT_BY_NUMERIC = MaterialPalette.TransparentByNumeric
local MODEL_DRAWN_BY_NUMERIC = MaterialPalette.ModelDrawnByNumeric
-- A sample holding this code draws no faces of its own and hides its
-- neighbours' faces against it, like solid rock nobody can see. It stands in
-- for space below a page's floor that was never generated. No material may
-- use this number.
PageFaceExtractor.HIDDEN_CODE = 255
assert(
	MaterialPalette.LegacyByNumeric[PageFaceExtractor.HIDDEN_CODE] == nil,
	"the hidden sample code collides with a material"
)
local FACE_VISIBILITY_BY_CODES = buffer.create(256 * 256)
for materialCode = 1, PageFaceExtractor.HIDDEN_CODE - 1 do
	-- A block drawn as a model has no faces; one beside it shows its face.
	if MODEL_DRAWN_BY_NUMERIC[materialCode] then
		continue
	end
	local transparent = TRANSPARENT_BY_NUMERIC[materialCode] == true
	for neighborCode = 0, 255 do
		local neighborTransparent =
			TRANSPARENT_BY_NUMERIC[neighborCode] == true
		local visible = neighborCode == MaterialPalette.AIR
			or MODEL_DRAWN_BY_NUMERIC[neighborCode] == true
			or (not transparent and neighborTransparent)
			or (
				transparent
				and neighborTransparent
				and neighborCode ~= materialCode
			)
		if visible then
			buffer.writeu8(
				FACE_VISIBILITY_BY_CODES,
				materialCode * 256 + neighborCode,
				1
			)
		end
	end
end

local FACE_OFFSETS = table.freeze({
	{ 1, 0, 0 },
	{ -1, 0, 0 },
	{ 0, 1, 0 },
	{ 0, -1, 0 },
	{ 0, 0, 1 },
	{ 0, 0, -1 },
})

local function faceIsVisible(
	materialCode: number,
	neighborCode: number
): boolean
	return buffer.readu8(
		FACE_VISIBILITY_BY_CODES,
		materialCode * 256 + neighborCode
	) == 1
end

-- The input contains a one-voxel border around the requested page. Face
-- Records pack voxel index, material byte, and face index into one u32 so mesh
-- emission never has to resample the world.
function PageFaceExtractor.ExtractInto(
	samples: buffer,
	sizeX: number,
	sizeY: number,
	sizeZ: number,
	records: buffer
): (number, number, number)
	local sampleSizeX = sizeX + 2
	local sampleSizeY = sizeY + 2
	local sampleSizeZ = sizeZ + 2
	assert(
		buffer.len(samples) == sampleSizeX * sampleSizeY * sampleSizeZ,
		"page sample buffer has the wrong length"
	)

	local maximumFaceCount = sizeX * sizeY * sizeZ * 6
	assert(
		buffer.len(records) >= maximumFaceCount * 4,
		"page face record buffer is too small"
	)
	local faceCount = 0
	local surfaceVoxelCount = 0
	local transparentFaceCount = 0
	local sampleLayerArea = sampleSizeX * sampleSizeZ
	local pageLayerArea = sizeX * sizeZ

	for localY = 0, sizeY - 1 do
		local sampleY = localY + 1
		-- Faces belong to the solid voxel they sit on, so a layer with nothing
		-- in it has none. Most of a tall page is such layers, and checking a
		-- layer four bytes at a time is far cheaper than visiting its voxels.
		local layerStart = sampleLayerArea * sampleY
		local layerEnd = layerStart + sampleLayerArea
		local empty = true
		local offset = layerStart
		while offset + 4 <= layerEnd do
			if buffer.readu32(samples, offset) ~= 0 then
				empty = false
				break
			end
			offset += 4
		end
		while empty and offset < layerEnd do
			if buffer.readu8(samples, offset) ~= 0 then
				empty = false
			end
			offset += 1
		end
		if empty then
			continue
		end
		for localZ = 0, sizeZ - 1 do
			local sampleZ = localZ + 1
			for localX = 0, sizeX - 1 do
				local sampleX = localX + 1
				local sampleIndex = sampleX
					+ sampleSizeX * sampleZ
					+ sampleLayerArea * sampleY
				local materialCode = buffer.readu8(samples, sampleIndex)
				if materialCode == 0
					or materialCode == PageFaceExtractor.HIDDEN_CODE
				then
					continue
				end

				local exposed = false
				local transparent =
					TRANSPARENT_BY_NUMERIC[materialCode] == true
				local voxelIndex = localX
					+ sizeX * localZ
					+ pageLayerArea * localY
				for faceIndex, offset in FACE_OFFSETS do
					local neighborIndex = sampleX + offset[1]
						+ sampleSizeX * (sampleZ + offset[3])
						+ sampleLayerArea * (sampleY + offset[2])
					local neighborCode = buffer.readu8(samples, neighborIndex)
					if faceIsVisible(materialCode, neighborCode) then
						buffer.writeu32(
							records,
							faceCount * 4,
							voxelIndex * 2048 + materialCode * 8 + faceIndex
						)
						faceCount += 1
						if transparent then
							transparentFaceCount += 1
						end
						exposed = true
					end
				end
				if exposed then
					surfaceVoxelCount += 1
				end
			end
		end
	end

	return faceCount, surfaceVoxelCount, transparentFaceCount
end

function PageFaceExtractor.Extract(
	samples: buffer,
	sizeX: number,
	sizeY: number,
	sizeZ: number
): (buffer, number, number, number)
	local scratch = buffer.create(sizeX * sizeY * sizeZ * 6 * 4)
	local faceCount, surfaceVoxelCount, transparentFaceCount =
		PageFaceExtractor.ExtractInto(
		samples,
		sizeX,
		sizeY,
		sizeZ,
		scratch
	)
	local records = buffer.create(faceCount * 4)
	if faceCount > 0 then
		buffer.copy(records, 0, scratch, 0, faceCount * 4)
	end
	return records, faceCount, surfaceVoxelCount, transparentFaceCount
end

return table.freeze(PageFaceExtractor)
