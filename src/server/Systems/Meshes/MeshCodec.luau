--!strict
--[[
	MeshCodec — decodes the mesh data modules written by tools/models/luau_mesh.py (Blender) into
	plain arrays an EditableMesh takes: positions, normals, box-projected UVs and faces.

	Pure (buffer + Vector2/Vector3 only), so it runs headless; MeshService does the engine part.

	Data layout (base64, little-endian), see luau_mesh.py:
	  [int16 x3 per vertex: position / step, relative to the piece centre]
	  [int8 x3 per vertex: normal * 127]            only when `smooth`
	  [uint16 x3 per triangle: 0-based vertex ids, counter-clockwise seen from outside]
	Flat pieces get one normal per triangle. UVs are box-projected (one material tile per 8
	studs) from the face's dominant normal axis, like the Blender scripts' FBX UVs.

	API:
	  MeshCodec.base64(text) -> buffer
	  MeshCodec.decode(piece) -> Decoded      errors on malformed data (generated files only)
]]

export type Piece = {
	name: string,
	vertices: number,
	triangles: number,
	smooth: boolean,
	step: number,
	centre: { number },
	size: { number },
	data: string,
}

export type Decoded = {
	-- Relative to `centre` (the MeshPart is placed there).
	positions: { Vector3 },
	normals: { Vector3 },
	uvs: { Vector2 },
	-- 1-based indices into positions / normals / uvs, three per face.
	faces: { { number } },
	faceNormals: { { number } },
	faceUVs: { { number } },
	centre: Vector3,
	size: Vector3,
}

local ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local UV_SCALE = 1 / 8
local PAD = string.byte("=")

local DECODE: { [number]: number } = {}
for index = 1, #ALPHABET do
	DECODE[string.byte(ALPHABET, index)] = index - 1
end

local MeshCodec = {}

function MeshCodec.base64(text: string): buffer
	local length = #text
	assert(length % 4 == 0, "MeshCodec: base64 length must be a multiple of 4")
	local padding = 0
	if length > 0 and string.byte(text, length) == PAD then
		padding = if string.byte(text, length - 1) == PAD then 2 else 1
	end
	local size = length // 4 * 3 - padding
	local out = buffer.create(size)
	local offset = 0
	for index = 1, length, 4 do
		local a, b, c, d = string.byte(text, index, index + 3)
		local va, vb = DECODE[a], DECODE[b]
		local vc = if c == PAD then 0 else DECODE[c]
		local vd = if d == PAD then 0 else DECODE[d]
		assert(va and vb and vc and vd, "MeshCodec: invalid base64 character")
		local n = va * 262144 + vb * 4096 + vc * 64 + vd
		for shift = 16, 0, -8 do
			if offset < size then
				buffer.writeu8(out, offset, bit32.band(bit32.rshift(n, shift), 255))
				offset += 1
			end
		end
	end
	return out
end

-- Box projection: the two axes other than the normal's dominant one.
local function axisOf(normal: Vector3): number
	local x, y, z = math.abs(normal.X), math.abs(normal.Y), math.abs(normal.Z)
	if x >= y and x >= z then
		return 1
	elseif y >= z then
		return 2
	end
	return 3
end

local function project(position: Vector3, axis: number): Vector2
	if axis == 1 then
		return Vector2.new(position.Y, position.Z) * UV_SCALE
	elseif axis == 2 then
		return Vector2.new(position.X, position.Z) * UV_SCALE
	end
	return Vector2.new(position.X, position.Y) * UV_SCALE
end

function MeshCodec.decode(piece: Piece): Decoded
	local bytes = MeshCodec.base64(piece.data)
	local count, triangles = piece.vertices, piece.triangles
	local expected = count * 6 + (if piece.smooth then count * 3 else 0) + triangles * 6
	assert(
		buffer.len(bytes) == expected,
		`MeshCodec: {piece.name} has {buffer.len(bytes)} bytes of mesh data, expected {expected}`
	)
	local centre = Vector3.new(piece.centre[1], piece.centre[2], piece.centre[3])

	local positions: { Vector3 } = table.create(count)
	local step = piece.step
	for index = 0, count - 1 do
		local at = index * 6
		positions[index + 1] = Vector3.new(
			buffer.readi16(bytes, at) * step,
			buffer.readi16(bytes, at + 2) * step,
			buffer.readi16(bytes, at + 4) * step
		)
	end
	local cursor = count * 6

	local vertexNormals: { Vector3 }? = nil
	if piece.smooth then
		local list: { Vector3 } = table.create(count)
		for index = 0, count - 1 do
			local at = cursor + index * 3
			local normal =
				Vector3.new(buffer.readi8(bytes, at), buffer.readi8(bytes, at + 1), buffer.readi8(bytes, at + 2))
			list[index + 1] = if normal.Magnitude > 0 then normal.Unit else Vector3.yAxis
		end
		vertexNormals = list
		cursor += count * 3
	end

	local normals: { Vector3 } = vertexNormals or table.create(triangles)
	local uvs: { Vector2 } = {}
	local uvIndex: { [number]: number } = {}
	local faces: { { number } } = table.create(triangles)
	local faceNormals: { { number } } = table.create(triangles)
	local faceUVs: { { number } } = table.create(triangles)

	-- One UV per (vertex, projection axis): shared inside a flat face's plane, seamed between axes.
	local function uvFor(vertex: number, axis: number): number
		local key = vertex * 3 + axis
		local existing = uvIndex[key]
		if existing then
			return existing
		end
		table.insert(uvs, project(positions[vertex] + centre, axis))
		uvIndex[key] = #uvs
		return #uvs
	end

	for index = 0, triangles - 1 do
		local at = cursor + index * 6
		local a = buffer.readu16(bytes, at) + 1
		local b = buffer.readu16(bytes, at + 2) + 1
		local c = buffer.readu16(bytes, at + 4) + 1
		assert(a <= count and b <= count and c <= count, `MeshCodec: {piece.name} face {index + 1} is out of range`)
		faces[index + 1] = { a, b, c }
		if vertexNormals then
			faceNormals[index + 1] = { a, b, c }
			faceUVs[index + 1] = {
				uvFor(a, axisOf(vertexNormals[a])),
				uvFor(b, axisOf(vertexNormals[b])),
				uvFor(c, axisOf(vertexNormals[c])),
			}
		else
			local cross = (positions[b] - positions[a]):Cross(positions[c] - positions[a])
			local normal = if cross.Magnitude > 1e-9 then cross.Unit else Vector3.yAxis
			table.insert(normals, normal)
			local n = #normals
			faceNormals[index + 1] = { n, n, n }
			local axis = axisOf(normal)
			faceUVs[index + 1] = { uvFor(a, axis), uvFor(b, axis), uvFor(c, axis) }
		end
	end

	return {
		positions = positions,
		normals = normals,
		uvs = uvs,
		faces = faces,
		faceNormals = faceNormals,
		faceUVs = faceUVs,
		centre = centre,
		size = Vector3.new(piece.size[1], piece.size[2], piece.size[3]),
	}
end

return table.freeze(MeshCodec)
