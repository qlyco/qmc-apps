-- Small pieces that fly around: blood, dirt and dust.
local GRAVITY = 0.006
local SPEED = 0.05
local LIFE = 40
local SIZE = 0.07

local sparks = {}
local pieces = {}

function sparks.clear()
  pieces = {}
end

function sparks.add(x, y, z, color, count)
  for _ = 1, count do
    table.insert(pieces, {
      x = x,
      y = y,
      z = z,
      speed_x = (math.random() - 0.5) * SPEED,
      speed_y = math.random() * SPEED * 1.6,
      speed_z = (math.random() - 0.5) * SPEED,
      color = color + math.random(0, 1),
      life = LIFE,
    })
  end
end

function sparks.update()
  for i = #pieces, 1, -1 do
    local piece = pieces[i]

    piece.speed_y -= GRAVITY
    piece.x += piece.speed_x
    piece.y = math.max(0.03, piece.y + piece.speed_y)
    piece.z += piece.speed_z
    piece.life -= 1

    if piece.life <= 0 then
      table.remove(pieces, i)
    end
  end
end

function sparks.draw()
  for _, piece in pieces do
    local x, y, size, distance = project3d(piece.x, piece.y, piece.z)

    if x then
      local width = math.max(1, size * SIZE)

      depth(distance)
      fillrect(x - width / 2, y - width / 2, width, width, piece.color)
    end
  end

  depth()
end

return sparks
