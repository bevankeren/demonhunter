-- Minimal Vector3 / CFrame with Roblox semantics, for headless runs only. Studio uses the real ones.
local V = {}
local function vec(x, y, z) return setmetatable({ X = x, Y = y, Z = z }, V) end
V.__index = function(v, key)
	if key == "Magnitude" then return math.sqrt(v.X * v.X + v.Y * v.Y + v.Z * v.Z) end
	if key == "Unit" then local m = v.Magnitude return vec(v.X / m, v.Y / m, v.Z / m) end
	return V[key]
end
V.__add = function(a, b) return vec(a.X + b.X, a.Y + b.Y, a.Z + b.Z) end
V.__sub = function(a, b) return vec(a.X - b.X, a.Y - b.Y, a.Z - b.Z) end
V.__unm = function(a) return vec(-a.X, -a.Y, -a.Z) end
V.__mul = function(a, b)
	if type(a) == "number" then return vec(a * b.X, a * b.Y, a * b.Z) end
	if type(b) == "number" then return vec(a.X * b, a.Y * b, a.Z * b) end
	return vec(a.X * b.X, a.Y * b.Y, a.Z * b.Z)
end
function V:Dot(o) return self.X * o.X + self.Y * o.Y + self.Z * o.Z end
function V:Cross(o) return vec(self.Y * o.Z - self.Z * o.Y, self.Z * o.X - self.X * o.Z, self.X * o.Y - self.Y * o.X) end
Vector3 = { new = function(x, y, z) return vec(x or 0, y or 0, z or 0) end }

-- p = position; r, u, b = right, up and back columns
local C = {}
local function cf(p, r, u, b) return setmetatable({ Position = p, RightVector = r, UpVector = u, back = b }, C) end
C.__index = function(c, key)
	if key == "LookVector" then return -c.back end
	return C[key]
end
function C:VectorToWorldSpace(v)
	local r, u, b = self.RightVector, self.UpVector, self.back
	return vec(r.X * v.X + u.X * v.Y + b.X * v.Z, r.Y * v.X + u.Y * v.Y + b.Y * v.Z, r.Z * v.X + u.Z * v.Y + b.Z * v.Z)
end
function C:VectorToObjectSpace(v) return vec(self.RightVector:Dot(v), self.UpVector:Dot(v), self.back:Dot(v)) end
function C:PointToWorldSpace(v) return self:VectorToWorldSpace(v) + self.Position end
function C:PointToObjectSpace(v) return self:VectorToObjectSpace(v - self.Position) end
C.__add = function(c, v) return cf(c.Position + v, c.RightVector, c.UpVector, c.back) end
C.__mul = function(a, b)
	return cf(a:PointToWorldSpace(b.Position), a:VectorToWorldSpace(b.RightVector), a:VectorToWorldSpace(b.UpVector), a:VectorToWorldSpace(b.back))
end
CFrame = {
	new = function(x, y, z)
		return cf(type(x) == "table" and x or vec(x or 0, y or 0, z or 0), vec(1, 0, 0), vec(0, 1, 0), vec(0, 0, 1))
	end,
	Angles = function(x, y, z)
		assert(x == 0 and z == 0, "shim: yaw only")
		local c, s = math.cos(y), math.sin(y)
		return cf(vec(0, 0, 0), vec(c, 0, -s), vec(0, 1, 0), vec(s, 0, c))
	end,
	lookAt = function(from, to)
		local back = (from - to).Unit
		local right = vec(0, 1, 0):Cross(back).Unit
		return cf(from, right, back:Cross(right), back)
	end,
}
