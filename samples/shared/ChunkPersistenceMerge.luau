--!strict

local ChunkPersistenceCodec = require(
	script.Parent:WaitForChild("ChunkPersistenceCodec")
)

export type MergeStatus =
	"Inserted" | "Updated" | "Idempotent" | "Conflict" | "Corrupt"

local ChunkPersistenceMerge = {}

local function sameEncodedSnapshot(a: any, b: any): boolean
	return type(a) == "table"
		and type(b) == "table"
		and a.SchemaVersion == b.SchemaVersion
		and a.Revision == b.Revision
		and a.Removed == b.Removed
		and a.Placed == b.Placed
		and a.States == b.States
end

function ChunkPersistenceMerge.MergeChunk(
	existing: any,
	proposed: any,
	expectedRevision: number
): (any, MergeStatus, number?)
	local proposedSnapshot =
		ChunkPersistenceCodec.DecodeSnapshot(proposed)
	if not proposedSnapshot then
		return existing, "Corrupt", nil
	end
	if existing == nil then
		if expectedRevision ~= 0 then
			return nil, "Conflict", 0
		end
		return proposed, "Inserted", proposedSnapshot.Revision
	end

	local existingSnapshot =
		ChunkPersistenceCodec.DecodeSnapshot(existing)
	if not existingSnapshot then
		return existing, "Corrupt", nil
	end
	local remoteRevision = existingSnapshot.Revision
	if sameEncodedSnapshot(existing, proposed) then
		return existing, "Idempotent", remoteRevision
	end
	if remoteRevision ~= expectedRevision then
		return existing, "Conflict", remoteRevision
	end
	if proposedSnapshot.Revision <= remoteRevision then
		-- Equal-revision/different-content proposals are concurrent branches.
		-- A lower revision is stale. Neither may replace persisted data.
		return existing, "Conflict", remoteRevision
	end
	return proposed, "Updated", proposedSnapshot.Revision
end

function ChunkPersistenceMerge.SameEncodedSnapshot(
	a: any,
	b: any
): boolean
	return sameEncodedSnapshot(a, b)
end

return table.freeze(ChunkPersistenceMerge)
