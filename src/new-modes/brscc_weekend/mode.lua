--[[
  BRSCC Race Weekend: tells the BRSCC Race Control app (apps/lua/brscc_race_control) that this race is a meeting.
  The app takes it from there: qualifying, then the races, relaunching AC between sessions.
]]
ac.store('.brscc.mode', 'weekend')
