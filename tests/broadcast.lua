-- Standalone HUD transition checks. Run luajit tests/broadcast.lua from the repository root.
package.path = 'src/brscc_race_control/?.lua;' .. package.path
function rgbm(r,g,b,m) return {r=r,g=g,b=b,mult=m} end
function vec2(x,y) return {x=x,y=y} end
local coords, texts
local function point(a) coords[#coords+1] = a end
local function noop() end
ui = {
  pushDWriteFont=noop, popDWriteFont=noop,
  measureDWriteText=function(t,s) return vec2(#t*s*0.53,s) end,
  dwriteDrawText=function(t,s,p,c) if c.mult > 0.01 then texts[#texts+1]=t end end,
  drawTriangleFilled=function(a,b,c) point(a);point(b);point(c) end
}
local H,P=require('hud_common'),require('hud_panels')
local function draw(scale,age,time,id)
  coords,texts={},{}
  H.now=time
  local w,h=P.messages({scale=scale,mode='practice',ticker={text='Car 158 - warning',age=age,id=id}},false)
  for _,p in ipairs(coords) do
    assert(p.x>=-0.01 and p.y>=-0.01 and p.x<=w+0.01 and p.y<=h+0.01)
  end
  assert(H.alpha==1)
  return w,h
end
for i,scale in ipairs({0.7,1,1.5,2}) do
  H.motion=true
  local w,h=draw(scale,0,0,i)
  for frame=1,480 do
    local u,v=draw(scale,frame/60,frame/60,i)
    assert(w==u and h==v)
    if frame==6 then assert(#coords==6 and #texts==0) end
    if frame==60 then assert(#texts==2 and texts[2]=='Car 158 - warning') end
    if frame==480 then assert(#coords==0 and #texts==0) end
  end
  draw(scale,0,8,i+100)
  assert(#texts==0)
  H.motion=false
  draw(scale,0,8,i+100)
  assert(#texts==2)
  assert(P.messages({mode='race',ticker={text='Car 158 - warning'}},false)==nil)
end
print('Broadcast transition checks passed at four scales')
