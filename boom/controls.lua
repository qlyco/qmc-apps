-- The game works with the buttons alone, or with WASD and the mouse.
local LEFT_CLICK = 1
local RIGHT_CLICK = 2
local MOUSE_SPEED = 0.0025

local controls = {}

local function is_clicked(click)
  local _, _, clicks = mouse()
  return bit32.btest(clicks, click)
end

local function find_direction(is_less, is_more)
  return (is_more and 1 or 0) - (is_less and 1 or 0)
end

function controls.walk()
  return find_direction(btn(3) or key("s"), btn(2) or key("w"))
end

function controls.sidestep()
  local is_holding = btn(6)
  return find_direction(key("a") or is_holding and btn(0), key("d") or is_holding and btn(1))
end

function controls.turn()
  return btn(6) and 0 or find_direction(btn(0), btn(1))
end

-- Returns the angle that the mouse turned.
function controls.look()
  local _, _, _, _, move_x = mouse()
  return move_x * MOUSE_SPEED
end

function controls.is_shooting()
  return btn(4) or is_clicked(LEFT_CLICK)
end

function controls.is_hitting()
  return btn(7) or is_clicked(RIGHT_CLICK)
end

function controls.is_swapping()
  local _, _, _, wheel = mouse()
  return btnp(5) or wheel ~= 0
end

return controls
