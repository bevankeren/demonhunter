-- ============================================================================
-- DEMON HUNTER AUTO-PARRY — 03 CATALOGS
-- Sourced from ReplicatedStorage.Assets.Animations (PlaceVersion 1869), Info/Components.luau,
-- Info/Weapons.luau and LocalEffectModules. Animations without hit markers have an estimated hitAt
-- (arm kinematics). Entries measured against a real attacker say so.
-- ============================================================================
local ClientCtx = rawget(_G, "__ClientCtxNS")
assert(type(ClientCtx) == "table", "[DH_AP] 01_config.lua must load before 03_catalogs.lua")

local Catalogs = {}

-- Speed curve of the common demon punches, measured over 44 live swings (PV1066):
-- 0.6x until track position 0.21-0.35 (median 0.26), then 1.0x until the hit.
local NPC_RELEASE = { windup = 0.6, at = 0.26, speed = 1 }

-- Weapon hitbox scale (Info/Weapons.luau)
Catalogs.WEAPON_REACH_MULT = {
	["Tanto"]                 = 0.80,
	["Tanto and Shotgun"]     = 0.85,
	["Katana"]                = 1.00,
	["Bokken"]                = 1.00,
	["Dual Katanas"]          = 1.02,
	["Stinger Katana"]        = 1.02,
	["Dual Chained Cleavers"] = 1.12,
	["Naginata"]              = 1.18,
	["Axe and Flail"]         = 1.65,
	["Axe and Flail Old"]     = 1.60,
	["Whip Blade"]            = 1.70,
}

-- Counter stances: NEVER parry on stance; record attacker counter state
Catalogs.COUNTER_STANCES = {
	["127455658277926"] = { name = "BiwaCounter1", path = "Skills.BiwaCounter1", len = 1.5 },
	["88279774840551"] = { name = "CompassIdle", path = "Skills.CompassIdle", len = 1.5 },
	["93526805085963"] = { name = "DeadCalmIdle", path = "Skills.DeadCalmIdle", len = 9.899 },
	["75592859905197"] = { name = "FlowerCounter", path = "Skills.FlowerCounter", len = 1.233 },
	["92290385806532"] = { name = "HatredCounter", path = "Skills.HatredCounter", len = 1.5 },
	["83182746744301"] = { name = "MistCounterStart", path = "Skills.MistCounterStart", len = 2.15 },
	["97577772044621"] = { name = "Muzan Counter1", path = "Skills.Muzan Counter1", len = 0.666 },
}

-- Non-threats: Idle, Walk, Run, Block, Parry, Emote, Dash, Victim, Chase, Disguise, shared Walk placeholder
Catalogs.NON_THREATS = {
	["507765000"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.jump.JumpAnim
	["507765644"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.climb.ClimbAnim
	["507766388"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.idle.Animation1
	["507766666"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.idle.Animation2
	["507767968"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.fall.FallAnim
	["507768375"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.toolnone.ToolNoneAnim
	["507770239"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.wave.WaveAnim
	["507770453"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.point.PointAnim
	["507770677"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.cheer.CheerAnim
	["507770818"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.laugh.LaughAnim
	["507771019"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.dance.Animation1
	["507771955"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.dance.Animation2
	["507772104"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.dance.Animation3
	["507776043"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.dance2.Animation1
	["507776720"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.dance2.Animation2
	["507776879"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.dance2.Animation3
	["507777268"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.dance3.Animation1
	["507777451"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.dance3.Animation2
	["507777623"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.dance3.Animation3
	["522635514"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.toolslash.ToolSlashAnim
	["522638767"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.toollunge.ToolLungeAnim
	["913376220"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.run.RunAnim
	["913384386"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.swim.Swim
	["913389285"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.swimidle.SwimIdle
	["913402848"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.walk.WalkAnim
	["2506281703"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.sit.SitAnim
	["12378268811"] = true, -- NPCAnimPacks.Random.1.AnimPack.Idle
	["12378278284"] = true, -- NPCAnimPacks.Random.1.AnimPack.Run
	["12378375317"] = true, -- NPCAnimPacks.Random.2.AnimPack.Idle
	["12381863669"] = true, -- NPCAnimPacks.Random.1.AnimPack.Walk
	["12934346904"] = true, -- NPCAnimPacks.Random.2.AnimPack.Run
	["14366558676"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.Wolf Form.Rig.Animate.mood.Animation1
	["14876461871"] = true, -- NPCAnimPacks.Custom.Hand_Demon.AnimPack.Idle
	["14878317306"] = true, -- NPCAnimPacks.Custom.Hand_Demon.AnimPack.Run
	["15011604559"] = true, -- NPCAnimPacks.Custom.Hand_Demon.AnimPack.Walk
	["15157494948"] = true, -- ReplicatedStorage.Assets.LocalEffects.Dead Calm.WaveMain.WavesAnim
	["15332597830"] = true, -- Dragons.1.Idle
	["15332775632"] = true, -- Dragons.3.Idle
	["15332787754"] = true, -- Dragons.2.Idle
	["15332793557"] = true, -- Dragons.4.Idle
	["17167863788"] = true, -- NPCAnimPacks.Custom.MuscleDemon.AnimPack.Idle
	["17167871661"] = true, -- NPCAnimPacks.Custom.MuscleDemon.AnimPack.Walk
	["17182750553"] = true, -- NPCAnimPacks.Custom.MuscleDemon.AnimPack.Run
	["17422723930"] = true, -- Crows.Sparrow.FallAnimation
	["17422725739"] = true, -- Crows.Crow.FallAnimation
	["71032877130645"] = true, -- Combat.Hantengu.ShakeBlock
	["71050494569645"] = true, -- Combat.Douma.Idle
	["71124725794503"] = true, -- Combat.Staff.Parry
	["71427912148671"] = true, -- Skills.DragonDrum2
	["71521914504970"] = true, -- NPCAnimPacks.Custom.CrawlerDemon.AnimPack.Idle
	["71598155674530"] = true, -- WalkAnims.R15.Front
	["71606063476678"] = true, -- Dash.Left
	["71693464673019"] = true, -- Combat.Tanto and Shotgun.TrueParry2
	["71800784980591"] = true, -- Combat.BloodScythe.Block
	["72171083748057"] = true, -- Combat.Akaza.Idle
	["72333654890167"] = true, -- WalkAnims.R15.Katana60.Left
	["72364695097771"] = true, -- PickupCart
	["72450142154357"] = true, -- Combat.Axe and Flail.ShakeBlock
	["72472824094931"] = true, -- Skills.FallBack
	["72597640653546"] = true, -- Skills.Gyokko Leap Tentacle Unsummon
	["72651986080809"] = true, -- Fishing.Idle
	["72674804227298"] = true, -- Skills.FlameFinish.Start
	["72683904367853"] = true, -- Combat.Dual Chained Cleavers.SheatheHip
	["72758291564957"] = true, -- Executions.Tanto_CutHead.Target
	["73040880717044"] = true, -- NPCAnimPacks.Custom.HeadlessDemon.AnimPack.Idle
	["73066968125976"] = true, -- Combat.Douma.Run
	["73079616652147"] = true, -- Skills.Leap
	["73085499674454"] = true, -- StaticPoses.Human.6
	["73091019103735"] = true, -- Combat.Katana.UnsheatheBack
	["73163750519104"] = true, -- Ravage Victim
	["73213476038034"] = true, -- Combat.WindFan.Block
	["73357363135932"] = true, -- Emotes.Hero
	["73437350165329"] = true, -- Combat.Akaza.TrueParry1
	["73656593336158"] = true, -- Dragons.4.Summon
	["73817672256866"] = true, -- Combat.Hairo.Run
	["73870334015444"] = true, -- NPCAnimPacks.Random.1.AnimPack.Stagger 1
	["73937956401541"] = true, -- Combat.KokushiboFF.Block
	["74057797513928"] = true, -- Combat.Spike.Idle
	["74171863804123"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.ForwardZip.LeftForwardZip
	["74201051808309"] = true, -- ReplicatedStorage.Assets.LocalEffects.Clothes.Accessory.Cat Ears and Tail.Cat Ears.Handle.EarRig.AnimationController.Idle
	["74284505044053"] = true, -- Combat.Dual Katanas.Run
	["74417041938842"] = true, -- Skills.BigTentacleIdle
	["74459846405451"] = true, -- NPCAnimPacks.Custom.TongueDemon.AnimPack.Idle
	["74547804360466"] = true, -- Combat.MuzanFF.TrueParry1
	["75160455324896"] = true, -- Emotes.Lean
	["75202916035828"] = true, -- Combat.Lightning.Run
	["75277128401149"] = true, -- Combat.Lightning.Parry
	["75300359649859"] = true, -- Combat.Tanto and Shotgun.Parry
	["75392976089397"] = true, -- Combat.Hantengu.TrueParry2
	["75421721832054"] = true, -- Fishing.Reel
	["75691260536015"] = true, -- Combat.Katana.SheatheHip
	["75758815354917"] = true, -- NPCIdle3
	["75931702704347"] = true, -- NPCAnimPacks.Custom.TongueDemon.AnimPack.Rest1
	["75976385481560"] = true, -- Combat.Tanto and Shotgun.Block
	["76129199213789"] = true, -- Combat.KokushiboFF.ShakeBlock
	["76194470402825"] = true, -- Chest_Craftable.Fall
	["76292834197907"] = true, -- Surge.Demon.3
	["76470960774946"] = true, -- Boss.Payload.CartWalk
	["76475788610473"] = true, -- Surge.Demon.Gon
	["76538480573160"] = true, -- Combat.TanjiroFF.Parry
	["76723533490274"] = true, -- NakimeIdle
	["76764782223483"] = true, -- Combat.Hantengu.Idle
	["76869741782805"] = true, -- Executions.CutHead.Character
	["76983955324300"] = true, -- Boat.BoatForward
	["77053694908834"] = true, -- Surge.Human.Point
	["77163410578144"] = true, -- Combat.Dual Chained Cleavers.TrueParry2
	["77447348107319"] = true, -- HipIdle
	["77545566335883"] = true, -- WalkAnims.R15.Katana60.Idle
	["77623887576794"] = true, -- HipIdleDual
	["77636060833428"] = true, -- NPCAnimPacks.Custom.FishDemon.AnimPack.Death
	["78507104056265"] = true, -- Yukkuri.Idle
	["78696337180989"] = true, -- Combat.Axe and Flail Old.Idle
	["78842215884900"] = true, -- Boss.Disguise.DisguiseTakeOff
	["79046104333295"] = true, -- Combat.Lightning.ShakeBlock
	["79477131646013"] = true, -- Emotes.Party
	["79524829546840"] = true, -- Combat.Zohakuten.Idle
	["79743997619193"] = true, -- Combat.Lightning.Block
	["79854314457646"] = true, -- Combat.Dual Chained Cleavers.ShakeBlock
	["79883731468594"] = true, -- WalkAnims.R15.Back
	["79917375053107"] = true, -- Chest_Craftable.Open
	["79931060920541"] = true, -- Combat.Dual Chained Cleavers.UnsheatheBack
	["80359140198314"] = true, -- Dream Demon.Idle
	["80436772670947"] = true, -- Emotes.Sit
	["80493816586079"] = true, -- Surge.Demon.2
	["80497377363701"] = true, -- Dodges.Back
	["80922745865100"] = true, -- Combat.Douma.TrueParry1
	["80925839677370"] = true, -- FruitySamaIdle
	["80930363906764"] = true, -- Skills.ChaseMove
	["81012073776578"] = true, -- Emotes.SaiyaWalk
	["81017776537126"] = true, -- Combat.MuzanFF.Block
	["81067471921915"] = true, -- Dodges.Left
	["81191219367186"] = true, -- Combat.Zohakuten.Run
	["81374843965353"] = true, -- WalkAnims.R15.Katana60.FrontLeft
	["81744172994500"] = true, -- Combat.Katana.Clean
	["81923430265298"] = true, -- Combat.Hairo.Block
	["81968103260990"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.WebSlingshot.SlingshotRelease.Release
	["82181532390172"] = true, -- NPCAnimPacks.Custom.LargeDemon.AnimPack.Walk
	["82244852074979"] = true, -- IDleForDemonification
	["82324761756400"] = true, -- Enmu.Idle
	["82458979142862"] = true, -- Surge.Rage
	["82477937976042"] = true, -- Surge.Demon.Dio
	["82755799717371"] = true, -- Combat.Biwa.Parry
	["83250873494294"] = true, -- Skills.BreathlessGrabVictim
	["83333085492040"] = true, -- WalkAnims.R15.FrontLeft
	["83514972355431"] = true, -- FinalForms.KokushiboFF.Awaken
	["83521880883449"] = true, -- NPCAnimPacks.Custom.SpiderDemon.AnimPack.Walk
	["83561244048152"] = true, -- Concussed
	["83653526003434"] = true, -- Combat.Hantengu.Block
	["83858219068160"] = true, -- Dash.Right
	["83883543909057"] = true, -- FinalForms.MuzanFF.Idle
	["83912348798874"] = true, -- NPCAnimPacks.Random.1.AnimPack.Stagger 4
	["83934251773658"] = true, -- Dragons.4.DeSummon
	["84113620179860"] = true, -- Combat.Douma.Parry
	["84159852769334"] = true, -- BloodSmithIdle
	["84251135698487"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.WebSwing.SwingRelease.Release1
	["84414311041079"] = true, -- Combat.Muzan BDA.Idle
	["84742113012145"] = true, -- Boat.BoatIdle
	["85037736919418"] = true, -- Combat.HairoForm.Idle
	["85205220393639"] = true, -- Skills.BreathlessGrabPlayer
	["85251339569471"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.WallClimb.WallRun
	["85424870206512"] = true, -- ReplicatedStorage.Assets.LocalEffects.Clothes.Accessory.Cat Ears and Tail.Cat Tail.Handle.TailRig.AnimationController.Idle
	["85644657271023"] = true, -- Combat.HairoForm.ShakeBlock
	["85733279724109"] = true, -- Training.Kendo
	["85775426325356"] = true, -- Combat.Spider.Idle
	["85797761111550"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.WallClimb.WallIdle
	["85811294873319"] = true, -- Skills.Flame Blast Charge
	["85853777091162"] = true, -- Combat.Akaza.Parry
	["85878759913943"] = true, -- Combat.Hairo.Idle
	["86106719543925"] = true, -- Combat.Axe and Flail Old.Block
	["86225524691526"] = true, -- Combat.Dual Chained Cleavers.Run
	["86231489933483"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.WebSwing.SwingRunning.SwingSprintRight
	["86443296832824"] = true, -- Combat.Dual Chained Cleavers.UnsheatheHip
	["86507086083195"] = true, -- Stagger.Stagger 1
	["86511726826107"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.WebWings.WebWingsGlide
	["86561536523108"] = true, -- NPCAnimPacks.Custom.TongueDemon.AnimPack.Run
	["86966880856914"] = true, -- Stagger.Stagger 2
	["87028473145300"] = true, -- Combat.Obi.Parry
	["87066948540277"] = true, -- Dragons.3.DeSummon
	["87103249890374"] = true, -- Boss.StringFather.Unfreeze
	["87495513814889"] = true, -- Crows.Crow.FlyAnimation
	["87548269537311"] = true, -- Skills.BirdCharge
	["87614406336679"] = true, -- WalkAnims.R6.Back
	["87809022966437"] = true, -- NPCAnimPacks.Custom.MantisDemon.AnimPack.Rest1
	["87859211715404"] = true, -- Combat.Spike.Run
	["88361827726149"] = true, -- NPCAnimPacks.Custom.SpiderDemon.AnimPack.Run
	["88368933020993"] = true, -- Combat.Dual Katanas.Parry
	["88396023546983"] = true, -- Combat.Akaza.TrueParry2
	["88458473579337"] = true, -- NPCAnimPacks.Custom.KyojinDemon.AnimPack.Run
	["88481602003355"] = true, -- WalkAnims.R6.Front
	["88752802494604"] = true, -- Executions.CutHead.Target
	["88804272106787"] = true, -- Executions.Bite.Character
	["88961740441405"] = true, -- Boss.Disguise.DisguisePutOn
	["89091955624654"] = true, -- TravellerSit2
	["89299283508044"] = true, -- ShoulderBash.RunLoop
	["89573959449482"] = true, -- Skills.ArrowBackflip
	["89765255533152"] = true, -- Combat.Hairo.ShakeBlock
	["89851876547934"] = true, -- Combat.Axe and Flail.Idle
	["89921238071461"] = true, -- GyokkoFish.NoShoot2
	["89968305646176"] = true, -- Stagger.Stagger 4
	["90174557518149"] = true, -- Coinflip
	["90435112506871"] = true, -- DashOld.Front
	["90446287780252"] = true, -- Combat.Obi.Block
	["90574371001101"] = true, -- Executions.ImpaleFist.Target
	["90604261848533"] = true, -- Dragons.1.Summon
	["90679777688877"] = true, -- NPCAnimPacks.Custom.HeadlessDemon.AnimPack.Run
	["91256311584396"] = true, -- Combat.YoriichiDoll.OffIdle
	["91312790744279"] = true, -- SisterBlackIdle
	["91371650969236"] = true, -- Combat.Dual Katanas.TrueParry2
	["91562570472342"] = true, -- Dragons.2.DeSummon
	["91794102537496"] = true, -- Emotes.Lay 2
	["91827392930431"] = true, -- Combat.Katana.SheatheBack
	["91999381267022"] = true, -- Skills.BloodTransfiguration
	["92034976433316"] = true, -- Combat.Staff.TrueParry1
	["92077092854708"] = true, -- StaticPoses.Demon.6
	["92275516271966"] = true, -- Skills.ArrowGlide
	["92352486012343"] = true, -- MaskChangeSlayer
	["92466884073490"] = true, -- Combat.HairoForm.TrueParry2
	["92472904926239"] = true, -- Skills.ChokeSlamVictim
	["92787243797189"] = true, -- Combat.Spider.Block
	["92818399467328"] = true, -- Combat.Obi.ObiIdle
	["92944632375931"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.WebZip.WebZipping.WebZipping
	["93003455486621"] = true, -- Boss.Enmu.GlowLoop
	["93243444392670"] = true, -- Combat.YoriichiDoll.Idle
	["93367214679595"] = true, -- Emotes.Lay
	["93388755402986"] = true, -- MaskChange
	["93394703231548"] = true, -- DemonBody.Right Arm
	["93396940740302"] = true, -- Dragons.3.Summon
	["93612766641612"] = true, -- DemonBody.Left Leg
	["93645738434511"] = true, -- Combat.Douma.TrueParry2
	["93658055869191"] = true, -- Combat.Naginata.Idle
	["93676017152660"] = true, -- NPCAnimPacks.Random.1.AnimPack.Rest2
	["93842525312842"] = true, -- Combat.Axe and Flail.Run
	["93861154974622"] = true, -- ArrowEyeBlinkLoop
	["93899802790502"] = true, -- GourdLoop
	["94007017738578"] = true, -- Combat.YoriichiDoll.TrueParry1
	["94021425258654"] = true, -- Combat.Enmu.TentacleIdle
	["94044829899451"] = true, -- MixAnim
	["94103660327565"] = true, -- WalkAnims.R15.Katana60.FrontRight
	["94178867522065"] = true, -- Chest_Craftable.Drop
	["94226430918722"] = true, -- ShoulderBash.StartUp
	["94918941506278"] = true, -- Combat.KokushiboFF.Parry
	["95518551825330"] = true, -- OrcaBarIdle
	["96065609330732"] = true, -- GatherAnim
	["96149634439351"] = true, -- CraftingSword
	["96276302852199"] = true, -- Combat.Spike.Parry
	["96277423673585"] = true, -- Knockback
	["96428750162705"] = true, -- Skills.PowerSurge
	["96624881624923"] = true, -- Skills.Gyokko Leap Tentacle Summon
	["96828940037177"] = true, -- FinalForms.KokushiboFF.Idle
	["97057492731450"] = true, -- Chest.Open
	["97308158358083"] = true, -- Combat.YoriichiDoll.TrueParry2
	["97325013684454"] = true, -- NPCAnimPacks.Custom.CrawlerDemon.AnimPack.Run
	["97972776319486"] = true, -- Combat.BloodScythe.Parry
	["97997865474556"] = true, -- StaticPoses.Demon.4
	["98046139241322"] = true, -- Executions.ImpaleFist.Character
	["98145867883177"] = true, -- FinalForms.TanjiroFF.Awaken
	["98169287473643"] = true, -- Surge.DemonRage
	["98182297336236"] = true, -- Boss.Enmu.EnmuThinking1
	["98415653883123"] = true, -- NPCAnimPacks.Custom.LargeDemon.AnimPack.Run
	["98447922312378"] = true, -- Surge.Demon.Boxer
	["98545743570641"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.LeapOfFaith.Leap1
	["98667244199650"] = true, -- Skills.WingRushLanded
	["98677117736472"] = true, -- Skills.ScytheGrab
	["98680835172232"] = true, -- NPCAnimPacks.Custom.LargeDemon.AnimPack.Idle
	["98688117724237"] = true, -- Combat.Hantengu.Run
	["99132336360396"] = true, -- FinalForms.MuzanFF.Awaken
	["99326649176074"] = true, -- Skills.Beast Victim
	["99337335297335"] = true, -- StaticPoses.Demon.5
	["99518441230651"] = true, -- WalkAnims.R6.Right
	["99528423578258"] = true, -- Dash.LeftHeavenly
	["99554068128725"] = true, -- Combat.Obi.TrueParry1
	["99682257335873"] = true, -- Combat.Axe and Flail Old.Run
	["99765045923472"] = true, -- Combat.MuzanFF.Parry
	["99843053829304"] = true, -- Dash.Front
	["99866841976407"] = true, -- Combat.Arrow.Idle
	["100279971334822"] = true, -- Skills.Ravage User
	["100477467113619"] = true, -- Combat.Whip Blade.SheatheHip
	["100631553451142"] = true, -- Combat.Dual Katanas.TrueParry1
	["100940212098327"] = true, -- RatAsylumIdle
	["101069319071404"] = true, -- ClownJuggle
	["101128610132870"] = true, -- Combat.Stinger Katana.Idle
	["101261368576276"] = true, -- Skills.DragonDrum1
	["101482607036277"] = true, -- NPCAnimPacks.Custom.TallDemon.AnimPack.Walk
	["101551898863362"] = true, -- Skills.Water Pot Idle
	["101578583691768"] = true, -- Training.Strength
	["102151112773078"] = true, -- DemonEyes.DemonEye.Idle
	["102191646635081"] = true, -- DashOld.Right
	["102639112186667"] = true, -- Combat.Spider.ShakeBlock
	["103254993189084"] = true, -- Gyokko Water Prison Vase Slap Victim
	["103562858477951"] = true, -- Skills.ViolentDragVictim
	["103684694554630"] = true, -- Combat.WindFan.TrueParry2
	["103695546360383"] = true, -- Combat.Douma.ShakeBlock
	["104409602179150"] = true, -- Beg
	["104738962471002"] = true, -- Skills.Left Vines
	["104913723932922"] = true, -- Dodges.Right
	["104936623268193"] = true, -- StaticPoses.Human.2
	["104968113779441"] = true, -- Skills.String Performance, Bursting Bloom Running
	["104983918382927"] = true, -- WalkAnims.R15.Katana60.Back
	["105020957541096"] = true, -- Skills.DragonDrum4
	["105238492896304"] = true, -- Combat.HairoForm.Run
	["105286948786022"] = true, -- Surge.donut_coaster
	["105491017710559"] = true, -- Skills.HoldHandOut
	["105627687084483"] = true, -- Combat.Spike.Block
	["105702841323090"] = true, -- Combat.KokushiboFF.Idle
	["105817579246790"] = true, -- Combat.MuzanFF.Idle
	["106227292273465"] = true, -- StaticPoses.Human.1
	["106240653762186"] = true, -- Combat.Enmu.Idle
	["106357662592147"] = true, -- KneelHit
	["106400975426796"] = true, -- DemonBody.Right Leg
	["106427899633271"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.Sprinting.Sprinting
	["106592190167482"] = true, -- Combat.YoriichiDoll.Block
	["106610687853422"] = true, -- Combat.BloodScythe.TrueParry1
	["106622986198569"] = true, -- Boss.Enmu.EnmuThinking2
	["106706012397456"] = true, -- Emotes.Win
	["106839411784865"] = true, -- WingFlap
	["106865293006767"] = true, -- Skills.Widespread Strikes User Miss
	["106888108493630"] = true, -- Executions.Tanto_CutHead.Character
	["106927628508735"] = true, -- Yukkuri.Bounce
	["106932477321060"] = true, -- Combat.Dual Katanas.Block
	["106990821208375"] = true, -- Dash.RightHeavenly
	["107128175853687"] = true, -- Skills.LB Static
	["107164284371905"] = true, -- ReplicatedStorage.Assets.Cutscenes.BDAUnlock.PlayerAnim
	["107259290877232"] = true, -- Boss.Slasher.SlasherLaugh
	["107267479831460"] = true, -- StaticPoses.Demon.3
	["107276574658660"] = true, -- Combat.Spike.TrueParry2
	["107380632772286"] = true, -- Combat.Whip Blade.Idle
	["107737193896352"] = true, -- ReplicatedStorage.Assets.Misc.LocalEffectModules.grow_limb.Animation
	["107805900369119"] = true, -- Combat.Biwa.Idle
	["107858988921663"] = true, -- Surge.Demon.DeathTheKidIdle
	["107920478133417"] = true, -- Combat.Whip Blade.TrueParry2
	["108034976866156"] = true, -- WalkCart
	["108049898723588"] = true, -- Combat.Dual Chained Cleavers.Clean
	["108055671806931"] = true, -- DashOld.Back
	["108143526383226"] = true, -- WalkAnims.R15.Right
	["108204599839299"] = true, -- Combat.Staff.Idle
	["108279877149282"] = true, -- Skills.Muzan Counter Victim
	["108295132787019"] = true, -- Combat.Hairo.TrueParry1
	["108408191432808"] = true, -- Emotes.Jojo
	["108481446426309"] = true, -- Combat.Akaza.Block
	["108531125125374"] = true, -- Skills.DragonDrum3
	["108610086662353"] = true, -- Combat.Akaza.ShakeBlock
	["108760162239083"] = true, -- GyokkoFish.Idle1
	["109004516552809"] = true, -- Combat.Hairo.Parry
	["109014956421856"] = true, -- Skills.ViolentDrag
	["109180861055962"] = true, -- NeedleIdle
	["109398150286441"] = true, -- Combat.Fist.Idle
	["109839887235552"] = true, -- Emotes.Kneel
	["109926169296501"] = true, -- Combat.WindFan.ShakeBlock
	["110337707074301"] = true, -- StaticPoses.Human.5
	["110344397836648"] = true, -- Skills.ScytheGrabbed
	["110399215810304"] = true, -- NPCAnimPacks.Custom.HeadlessDemon.AnimPack.Rest1
	["110448524653947"] = true, -- Combat.BloodScythe.ShakeBlock
	["110496387563357"] = true, -- Surge.Demon.Seven
	["110800080373296"] = true, -- WheelsCart
	["110951047736185"] = true, -- Training.Weight
	["111206993051398"] = true, -- Combat.Dual Chained Cleavers.Block
	["111573716746867"] = true, -- Skills.ScytheGrabTarget2
	["111763375192552"] = true, -- NPCAnimPacks.Custom.MantisDemon.AnimPack.Run
	["112219784974958"] = true, -- Combat.Hantengu.Parry
	["112276689252207"] = true, -- WalkAnims.R15.Katana60.BackLeft
	["112303977900560"] = true, -- Combat.Gyokko.Idle
	["112375120991004"] = true, -- Skills.CompassNeedle
	["112406188403527"] = true, -- Skills.SwampDiveIn
	["112406737271457"] = true, -- Smith
	["112477441398103"] = true, -- Combat.Biwa.Block
	["112507378587136"] = true, -- Combat.Biwa.TrueParry1
	["112538477341286"] = true, -- WalkAnims.R15.BackRight
	["112667259178582"] = true, -- Combat.Staff.TrueParry2
	["112893089167952"] = true, -- Combat.Speed Augmentation.Idle
	["113069076936337"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.WebSwing.Swinging.Swinging1
	["113129336171778"] = true, -- Surge.Human.Point2
	["113326591841193"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.WebZip.WebZipPointLaunch.WebZipLaunch
	["113439019249593"] = true, -- DemonEyes.DemonEye.Walk
	["113721486207116"] = true, -- StaticPoses.Demon.1
	["113945806494041"] = true, -- Emotes.Caramel
	["114048688983122"] = true, -- NPCAnimPacks.Custom.SpiderDemon.AnimPack.Idle
	["114074658193494"] = true, -- NPCAnimPacks.Custom.TallDemon.AnimPack.Run
	["114117162993657"] = true, -- Run
	["114135583154550"] = true, -- GourdStart
	["114354349922028"] = true, -- Combat.Tanto and Shotgun.ShakeBlock
	["114402811519895"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.WallClimb.WallClimb
	["114445286681719"] = true, -- Combat.Lightning.TrueParry2
	["114547147529911"] = true, -- Combat.Whip Blade.TrueParry1
	["114566594544016"] = true, -- Combat.Tanto.Idle
	["114625436002493"] = true, -- Surge.Demon.1
	["115453815231914"] = true, -- Boss.Payload.CartIdle
	["115886622311202"] = true, -- Combat.Dual Chained Cleavers.SheatheBack
	["115898286499910"] = true, -- StaticPoses.Human.4
	["115903756418657"] = true, -- GyokkoFish.NoShoot1
	["115913949125946"] = true, -- Combat.MuzanFF.TrueParry2
	["116055688589209"] = true, -- Emotes.Chocolate
	["116136847987328"] = true, -- GyokkoFish.Idle2
	["116539710010457"] = true, -- Combat.TanjiroFF.TrueParry1
	["116805124228070"] = true, -- Combat.Dual Chained Cleavers.TrueParry1
	["116918471021511"] = true, -- Emotes.Cool
	["116942788792584"] = true, -- WalkAnims.R15.Katana60.UpperBody
	["117005962782596"] = true, -- ReplicatedStorage.Assets.Cutscenes.BDAUnlock.CamRigAnim
	["117010851242485"] = true, -- DemonBody.Rest2
	["117115089419392"] = true, -- NPCAnimPacks.Custom.HeadlessDemon.AnimPack.Walk
	["117123240603493"] = true, -- Haircut
	["117163038360410"] = true, -- Combat.BloodScythe.Run
	["117321182074252"] = true, -- Dream Demon Arm.Spawn
	["117365583505454"] = true, -- DemonBody.Left Arm
	["117598323173803"] = true, -- StaticPoses.Demon.2
	["117628524806489"] = true, -- Combat.Spider.Run
	["117830292714989"] = true, -- Combat.BloodScythe.TrueParry2
	["117963914767236"] = true, -- Emotes.Mball
	["118055557103624"] = true, -- Weapon_Run
	["118160172182682"] = true, -- DashOld.Left
	["118346090976327"] = true, -- WalkAnims.R6.Left
	["118722639021579"] = true, -- Surge.Demon.Roger
	["118759574287981"] = true, -- TravellerSit
	["118913258585023"] = true, -- Combat.Hantengu.TrueParry1
	["119072685344185"] = true, -- Combat.YoriichiDoll.ShakeBlock
	["119247900640561"] = true, -- SisterWhiteIdle
	["119349797718359"] = true, -- Emotes.Griddy
	["119555053853410"] = true, -- NPCAnimPacks.Random.1.AnimPack.Stagger 2
	["119587013984794"] = true, -- Skills.ChokeSlamGrab
	["119692692428907"] = true, -- Skills.BreathlessReload
	["119894919058456"] = true, -- Surge.Demon.Nappa
	["120028870319989"] = true, -- Wolf.Walk
	["120286338786789"] = true, -- WalkAnims.R15.Left
	["120644695534327"] = true, -- Surge.Human.AlibabaIdle
	["120692899194539"] = true, -- Combat.HairoForm.Block
	["120848634323654"] = true, -- SpinRigIdle
	["121170550009303"] = true, -- Combat.Axe and Flail Old.Parry
	["121281281840937"] = true, -- Combat.WindFan.Parry
	["121327497987657"] = true, -- WalkAnims.R15.FrontRight
	["121625525304255"] = true, -- Combat.Axe and Flail.TrueParry2
	["121896631188944"] = true, -- Combat.Zohakuten.Unsheathe
	["121963299928334"] = true, -- SpinCharacterIdle
	["122292856461363"] = true, -- Combat.TanjiroFF.ShakeBlock
	["122466712054436"] = true, -- Combat.Spider BDA Form.Idle
	["122513833077667"] = true, -- Skills.DragonIdle
	["123172083997574"] = true, -- FlyinIdle
	["123311655775258"] = true, -- Skills.AkazaRun
	["123812187971848"] = true, -- Dragons.2.Summon
	["123853550644747"] = true, -- Combat.YoriichiDoll.Parry
	["124304359157304"] = true, -- Combat.Axe and Flail.Block
	["124596214105966"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.WebSwing.SwingRunning.DefaultSwing
	["124861049501195"] = true, -- Combat.Douma.Block
	["124881886231346"] = true, -- WingsIdle
	["124905406259409"] = true, -- Fishing.Cast
	["124916563127276"] = true, -- Combat.TanjiroFF.Idle
	["124934275009019"] = true, -- Combat.Tanto and Shotgun.TrueParry1
	["125351002497435"] = true, -- Combat.Hairo.TrueParry2
	["125360611151226"] = true, -- NPCAnimPacks.Custom.FishDemon.AnimPack.Idle
	["125420324432757"] = true, -- Skills.WingRushVictim
	["125602053151925"] = true, -- Combat.HairoForm.TrueParry1
	["125717704748279"] = true, -- NPCAnimPacks.Custom.TallDemon.AnimPack.Idle
	["125822720470610"] = true, -- NPCAnimPacks.Random.1.AnimPack.Stagger 3
	["125912849736731"] = true, -- Combat.Whip Blade.Run
	["126007974107582"] = true, -- Combat.TanjiroFF.TrueParry2
	["126021211090309"] = true, -- Combat.Staff.ShakeBlock
	["126132545746233"] = true, -- NPCAnimPacks.Custom.SpiderDemon.AnimPack.Rest1
	["126237229768718"] = true, -- Combat.Axe and Flail Old.TrueParry1
	["126367986143032"] = true, -- Boss.Temari.TemariIdle
	["126625962112811"] = true, -- LandonAsylumIdle
	["127143622170637"] = true, -- Cart Push Anim
	["127330636167524"] = true, -- Combat.Biwa.ShakeBlock
	["127810206790475"] = true, -- Combat.Dual Chained Cleavers.Idle
	["127862008679455"] = true, -- NPCIdle1
	["128183383289864"] = true, -- Combat.Katana.UnsheatheHip
	["128591939154146"] = true, -- WalkAnims.R15.BackLeft
	["128714198832917"] = true, -- ReplicatedStorage.Assets.Cutscenes.BDAUnlock.MuzanArmAnim
	["128811601483666"] = true, -- Combat.Axe and Flail Old.ShakeBlock
	["128843968369817"] = true, -- Skills.ChargeRoar
	["128936907345313"] = true, -- NPCAnimPacks.Custom.CrawlerDemon.AnimPack.Full AOE Roar (shared Walk placeholder)
	["129080844727872"] = true, -- WalkAnims.R15.Katana60.BackRight
	["129164272936028"] = true, -- Combat.Lightning.Idle
	["129261379773918"] = true, -- Skills.PuppetIdle
	["129680463593487"] = true, -- Skills.ArrowGlideLoop
	["129944987841103"] = true, -- Kneel
	["130020902917175"] = true, -- Combat.Biwa.TrueParry2
	["130069256343534"] = true, -- Combat.Axe and Flail.Parry
	["130116437131963"] = true, -- WalkAnims.R15.Katana60.Front
	["130208100902297"] = true, -- Combat.Spike.TrueParry1
	["130387604660249"] = true, -- LeaderIdle
	["130398902456012"] = true, -- WalkAnims.R15.Katana60.Right
	["130796098104664"] = true, -- Combat.Lightning.TrueParry1
	["130888408176519"] = true, -- Boss.Zenitsu.SleepLoop
	["130997589768617"] = true, -- Combat.Biwa.Run
	["131057803334387"] = true, -- Digging
	["131316011544660"] = true, -- Combat.Obi.Idle
	["131336957610161"] = true, -- Training.WeightIdle
	["131604820741683"] = true, -- Surge.Ragenavy
	["131643260964358"] = true, -- Dash.Back
	["131694692320293"] = true, -- FinalForms.TanjiroFF.Idle
	["131845025016760"] = true, -- Emotes.Thinking
	["132073401969475"] = true, -- Skills.Gyokko Water Prison Vase Slap Victim Idle
	["132117686941025"] = true, -- Combat.Demon Flames.Idle
	["132236801656952"] = true, -- Skills.ChargeFocusedRoar
	["132280220307192"] = true, -- Boat.BoatRight
	["132281601554669"] = true, -- Chest_Craftable.Shake
	["132449539858548"] = true, -- Combat.Spike.ShakeBlock
	["132450260489872"] = true, -- NPCAnimPacks.Custom.MantisDemon.AnimPack.Idle
	["132479053466655"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.WebSwing.SwingRunning.SwingSprintLeft
	["132525123639890"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.WallClimb.WallJump
	["132700641834356"] = true, -- Combat.KokushiboFF.TrueParry2
	["132785177126250"] = true, -- Combat.Whip Blade.Block
	["132863124982708"] = true, -- NPCAnimPacks.Custom.MantisDemon.AnimPack.Walk
	["133184371707693"] = true, -- Combat.WindFan.Idle
	["133203371085547"] = true, -- StaticPoses.Human.3
	["133226497780010"] = true, -- SonicWingsIdle
	["133392949142908"] = true, -- Combat.WindFan.TrueParry1
	["133491213988607"] = true, -- NPCAnimPacks.Custom.CrawlerDemon.AnimPack.Rest1
	["133570756243137"] = true, -- Combat.Axe and Flail.TrueParry1
	["133581277490404"] = true, -- Combat.Tanto and Shotgun.Idle
	["133629220231075"] = true, -- Combat.Dual Chained Cleavers.Parry
	["134111283076347"] = true, -- DemonBody.Rest1
	["134179197729684"] = true, -- NPCIdle2
	["134542019742925"] = true, -- Hostage
	["134769488191919"] = true, -- Executions.PierceChestBlade.Character
	["134836702756175"] = true, -- Combat.TanjiroFF.Block
	["135397400295572"] = true, -- Chest.Appear
	["135431737944599"] = true, -- NPCAnimPacks.Custom.TongueDemon.AnimPack.Walk
	["135810092972699"] = true, -- Skills.EnmuGrabbed
	["135855976104070"] = true, -- Skills.One Inch Victim
	["135875150591893"] = true, -- ArrowEyeIdle
	["135885628542581"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.WebZip.WebZipLand.WebZipLand
	["135920708784644"] = true, -- UltEnd
	["135976588578169"] = true, -- Combat.Whip Blade.ShakeBlock
	["136010417248020"] = true, -- Combat.Sonic.Idle
	["136209272921171"] = true, -- NPCAnimPacks.Custom.KyojinDemon.AnimPack.Rest1
	["136333322336401"] = true, -- Emotes.Hakari
	["136467213651679"] = true, -- NeedleUse
	["136610692833285"] = true, -- Combat.KokushiboFF.TrueParry1
	["136844734744434"] = true, -- Executions.PierceChestBlade.Target
	["136893351277027"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.ForwardZip.RightForwardZip
	["136945454322585"] = true, -- NPCIdlePonder
	["137119387312769"] = true, -- Crows.Sparrow.FlyAnimation
	["137180514937162"] = true, -- Surge.TyssonKidd
	["137312607338749"] = true, -- Biwa Door Open New
	["137316361717571"] = true, -- Skills.AkazaBarrageNew.Run
	["137357165890353"] = true, -- Skills.StoneUltHit
	["137393103524267"] = true, -- Combat.Dual Katanas.ShakeBlock
	["137436487987645"] = true, -- Skills.SerpentPose
	["137462257417922"] = true, -- Combat.MuzanFF.ShakeBlock
	["137659020271162"] = true, -- Boat.BoatLeft
	["137850876234434"] = true, -- Executions.Bite.Target
	["137927747805657"] = true, -- Stagger.Stagger 3
	["137974731274585"] = true, -- Combat.Tanto.ShakeBlock
	["137992129578928"] = true, -- Combat.Katana.Idle
	["138002499635339"] = true, -- NPCAnimPacks.Custom.FishDemon.AnimPack.Run
	["138105956788767"] = true, -- NPCAnimPacks.Random.1.AnimPack.Rest1
	["138325521087130"] = true, -- Combat.Spider.Parry
	["138329554429775"] = true, -- ReplicatedStorage.Modules.Spiderman.Modules.Functions.AnimationController.WebSlingshot.SlingshotPull.Pulling
	["138485359283612"] = true, -- Combat.Obi.TrueParry2
	["138690234205033"] = true, -- Kneel_2
	["138716451296446"] = true, -- Emotes.Flame
	["138721725445229"] = true, -- Skills.ScytheGrabTarget
	["138779565167341"] = true, -- Skills.HatredCounterVictim
	["138895451954816"] = true, -- Combat.Whip Blade.SheatheBack
	["138960021986806"] = true, -- TailIdle
	["139070487448210"] = true, -- IdleCart
	["139117659401583"] = true, -- Guardbreak
	["139353757614013"] = true, -- Combat.Obi.ShakeBlock
	["139376339990869"] = true, -- Skills.TransparentWorldAwaken
	["139568344738990"] = true, -- Skills.Widespread Strikes Enemy
	["139777288085913"] = true, -- Combat.Axe and Flail Old.TrueParry2
	["139809163081397"] = true, -- Biwa Door Open
	["139885908709087"] = true, -- NPCAnimPacks.Custom.KyojinDemon.AnimPack.Idle
	["139947073477903"] = true, -- Dragons.1.DeSummon
	["140241589687802"] = true, -- ArrowEyeBlink
	["140327824611631"] = true, -- Skills.Gyokko Leap Tentacle Idle
	["140528572828307"] = true, -- StoneSheathe
	["140609305848394"] = true, -- Surge.NavyXFlame
	["140642742615458"] = true, -- Combat.BloodScythe.Idle
}

-- Verified attack animations (per-AnimID timing, multiHits, hitbox geometry, flags)
Catalogs.ATTACKS = {
	["131527328533039"] = { name = "SwampDomainLunge", cat = "bda", hitAt = 0.592, len = 1.083, reach = 18.0, width = 9.0, shape = "lane" },
	["78278065055566"] = { name = "AirLunge", cat = "bda", hitAt = 0.36, len = 1.169, reach = 18.0, width = 9.0, shape = "lane" },
	["115811373840994"] = { name = "GroundLunge", cat = "bda", hitAt = 0.34, len = 2.933, reach = 18.0, width = 9.0, shape = "lane" },
	["119363116513686"] = { name = "GyokkoFish Shoot1", cat = "bda", hitAt = 0.275, len = 0.583, reach = 32.0, width = 8.0, shape = "ray" },
	["87525028513169"] = { name = "GyokkoFish Shoot2", cat = "bda", hitAt = 0.275, len = 0.583, reach = 32.0, width = 8.0, shape = "ray" },
	["119590689966678"] = { name = "MuzanTentacleM1", cat = "bda", hitAt = 0.3, len = 0.866, reach = 16.0, width = 8.5, shape = "lane" },
	["74625746895551"] = { name = "FX Crazed Wood Dragons Animation", cat = "bda", hitAt = 0.375, len = 1.333, reach = 20.0, width = 12.0, shape = "lane" },
	["96595616167678"] = { name = "FX Dragon Stomp Chomp", cat = "bda", hitAt = 0.299, len = 0.666, reach = 20.0, width = 12.0, shape = "lane" },
	["96536235503504"] = { name = "FX Flame Call Dragon", cat = "bda", hitAt = 1.5, len = 3.516, reach = 20.0, width = 12.0, shape = "lane" },
	["118930468004667"] = { name = "FX Insect Super Animation2", cat = "bda", hitAt = 0.391, len = 0.8, reach = 20.0, width = 12.0, shape = "lane" },
	["71396316517368"] = { name = "FX Speed Clones Animation2", cat = "bda", hitAt = 0.358, len = 0.833, reach = 20.0, width = 12.0, shape = "lane" },
	["118722335179354"] = { name = "ShoulderBash Bash", cat = "bda", hitAt = 0.35, len = 0.649, reach = 14.0, width = 8.5, shape = "lane" },
	["117584575203141"] = { name = "ShoulderBash Bash_", cat = "bda", hitAt = 0.35, len = 0.6, reach = 14.0, width = 8.5, shape = "lane" },
	["96957897890995"] = { name = "360° Slash", cat = "bda", hitAt = 0.332, len = 1.066, reach = 16.0, width = 10.0, shape = "circle" },
	["72563736191373"] = { name = "8LayeredObi", cat = "bda", hitAt = 0.41, len = 1.066, reach = 24.0, width = 12.0, shape = "cone", coneHalfDeg = 45 },
	["120156202736827"] = { name = "AkazaBarrage", cat = "bda", hitAt = 0.56, len = 1.933, reach = 16.0, width = 9.0, shape = "lane", multiHits = { 0.56, 0.84, 1.24, 1.48 } },
	["118609756944691"] = { name = "Barrage", cat = "bda", hitAt = 0.45, len = 2.833, reach = 18.0, width = 10.0, shape = "lane", multiHits = { 0.45, 0.7, 1.04, 1.37, 1.7, 2.36 } },
	["107953342508643"] = { name = "Startup", cat = "bda", hitAt = 0.36, len = 0.8, reach = 16.0, width = 9.0, shape = "lane" },
	["102214001755082"] = { name = "AkazaDash", cat = "bda", hitAt = 0.22, len = 0.6, reach = 20.0, width = 9.0, shape = "lane" },
	["87012249256899"] = { name = "AkazaImpact", cat = "bda", hitAt = 0.28, len = 0.899, reach = 26.0, width = 11.0, shape = "ray" },
	["91418568586803"] = { name = "Animation", cat = "bda", hitAt = 1.225, len = 6.816, reach = 16.0, width = 10.0, shape = "lane", multiHits = { 1.225, 1.925, 2.192, 2.458, 2.725, 3.008, 3.258, 3.842 } },
	["119939967381751"] = { name = "ArrowBlast", cat = "bda", hitAt = 0.65, len = 1.333, reach = 42.0, width = 9.5, shape = "ray" },
	["138257277069985"] = { name = "BigTentacleGrab", cat = "bda", hitAt = 0.46, len = 0.949, reach = 22.0, width = 10.0, shape = "lane", isGrab = true, resp = "dodge" },
	["102128152867347"] = { name = "BigTentacleGrabSlam", cat = "bda", hitAt = 0.33, len = 1.183, reach = 20.0, width = 16.0, shape = "circle" },
	["79085821896503"] = { name = "Bite Lunge", cat = "bda", hitAt = 0.36, len = 1.266, reach = 18.0, width = 8.0, shape = "lane" },
	["124518003701814"] = { name = "BiwaCounter2", cat = "bda", hitAt = 0.19, len = 0.333, reach = 18.0, width = 14.0, shape = "circle" },
	["106233325392511"] = { name = "BiwaKick", cat = "bda", hitAt = 0.42, len = 0.833, reach = 14.0, width = 8.5, shape = "lane" },
	["138423271130732"] = { name = "BiwaPlay", cat = "bda", hitAt = 0.32, len = 0.5, reach = 24.0, width = 24.0, shape = "circle" },
	["74209773625238"] = { name = "Blood Barrage", cat = "bda", hitAt = 0.35, len = 1.483, reach = 18.0, width = 10.0, shape = "lane", multiHits = { 0.35, 0.54, 0.75, 0.95, 1.14, 1.3 } },
	["92532477998146"] = { name = "ChokeSlamStart", cat = "bda", hitAt = 0.43, len = 0.899, reach = 14.0, width = 8.5, shape = "lane", isGrab = true, resp = "dodge" },
	["128032631371238"] = { name = "Claw Slash Upgrade1", cat = "bda", hitAt = 0.48, len = 1.333, reach = 22.0, width = 8.5, shape = "ray" },
	["118926680723650"] = { name = "Cross Slash", cat = "bda", hitAt = 0.45, len = 1.0, reach = 16.0, width = 10.0, shape = "lane", multiHits = { 0.45, 0.67 } },
	["77889851643606"] = { name = "Crosscut", cat = "bda", hitAt = 0.641, len = 0.833, reach = 16.0, width = 10.0, shape = "lane" },
	["104122836383954"] = { name = "Defense Slash", cat = "bda", hitAt = 0.325, len = 1.0, reach = 16.0, width = 10.0, shape = "lane" },
	["114340781713624"] = { name = "DemonRush1", cat = "bda", hitAt = 0.15, len = 0.55, reach = 16.0, width = 10.0, shape = "lane" },
	["84985418077453"] = { name = "DemonRush2", cat = "bda", hitAt = 0.508, len = 0.666, reach = 16.0, width = 10.0, shape = "lane" },
	["92152459771696"] = { name = "DemonRushSlide", cat = "bda", hitAt = 0.208, len = 0.416, reach = 16.0, width = 10.0, shape = "lane" },
	["89095510554584"] = { name = "Devastating Slash", cat = "bda", hitAt = 0.58, len = 0.883, reach = 14.0, width = 9.0, shape = "lane" },
	["113392798102136"] = { name = "Domain", cat = "bda", hitAt = 0.6, len = 0.983, reach = 24.0, width = 24.0, shape = "circle", isGrab = true, resp = "dodge" },
	["128749455197283"] = { name = "DomainThrow", cat = "bda", hitAt = 0.42, len = 0.833, reach = 30.0, width = 10.0, shape = "ray" },
	["109536961481134"] = { name = "Dragon Stomp", cat = "bda", hitAt = 0.36, len = 0.916, reach = 24.0, width = 24.0, shape = "circle", groundOnly = true },
	["117364061512809"] = { name = "DragonJump", cat = "bda", hitAt = 0.64, len = 1.116, reach = 22.0, width = 16.0, shape = "circle" },
	["78213358162314"] = { name = "DynamiteThrow", cat = "bda", hitAt = 0.175, len = 0.55, reach = 16.0, width = 10.0, shape = "lane" },
	["136551532600073"] = { name = "Earth Shatter", cat = "bda", hitAt = 0.6, len = 1.516, reach = 22.0, width = 22.0, shape = "circle", groundOnly = true },
	["124104632845715"] = { name = "Enmu Blast", cat = "bda", hitAt = 0.26, len = 0.75, reach = 28.0, width = 10.0, shape = "ray" },
	["104391580726106"] = { name = "EnmuGrab1", cat = "bda", hitAt = 0.44, len = 0.949, reach = 18.0, width = 9.0, shape = "lane", isGrab = true, resp = "dodge" },
	["96232760325828"] = { name = "EnmuGrab2", cat = "bda", hitAt = 0.58, len = 1.166, reach = 18.0, width = 9.0, shape = "lane", isGrab = true, resp = "dodge" },
	["135980981998071"] = { name = "FanJump", cat = "bda", hitAt = 0.96, len = 1.483, reach = 22.0, width = 22.0, shape = "circle" },
	["130282829339900"] = { name = "FanPush", cat = "bda", hitAt = 0.42, len = 0.75, reach = 24.0, width = 12.0, shape = "cone", coneHalfDeg = 42 },
	["112885403189948"] = { name = "FanPush__", cat = "bda", hitAt = 0.37, len = 0.649, reach = 24.0, width = 12.0, shape = "cone", coneHalfDeg = 42 },
	["82338497151562"] = { name = "Feint Kick", cat = "bda", hitAt = 0.45, len = 1.0, reach = 13.0, width = 7.5, shape = "lane" },
	["71130209460553"] = { name = "Flame Blast", cat = "bda", hitAt = 0.38, len = 0.75, reach = 38.0, width = 10.0, shape = "ray" },
	["108555089179505"] = { name = "Flame Explosion", cat = "bda", hitAt = 0.4, len = 1.883, reach = 20.0, width = 20.0, shape = "circle", multiHits = { 0.4, 0.92 } },
	["129090701038590"] = { name = "Flame Pillar", cat = "bda", hitAt = 0.36, len = 0.833, reach = 20.0, width = 20.0, shape = "circle", groundOnly = true },
	["93333371685674"] = { name = "Flame Rush", cat = "bda", hitAt = 0.46, len = 2.599, reach = 18.0, width = 10.0, shape = "lane", multiHits = { 0.46, 0.8, 1.14, 1.47, 1.8, 2.14 } },
	["86745578470012"] = { name = "Flame Rush2", cat = "bda", hitAt = 0.74, len = 1.149, reach = 18.0, width = 10.0, shape = "lane" },
	["94041242066310"] = { name = "FocusedRoar", cat = "bda", hitAt = 0.16, len = 0.316, reach = 24.0, width = 12.0, shape = "cone", coneHalfDeg = 40 },
	["127551173527438"] = { name = "Frozen Lotus", cat = "bda", hitAt = 0.27, len = 1.316, reach = 20.0, width = 20.0, shape = "circle", multiHits = { 0.27, 0.67, 0.94 } },
	["109044393391277"] = { name = "Fuga Air", cat = "bda", hitAt = 1.32, len = 2.0, reach = 36.0, width = 14.0, shape = "ray" },
	["98144156566152"] = { name = "Gyokko Leap Tentacle Attack", cat = "bda", hitAt = 0.5, len = 1.233, reach = 20.0, width = 10.0, shape = "lane" },
	["129848424776188"] = { name = "Gyokko Leap of Faith", cat = "bda", hitAt = 0.96, len = 1.416, reach = 22.0, width = 18.0, shape = "circle" },
	["74886069022901"] = { name = "Gyokko Pot", cat = "bda", hitAt = 0.62, len = 1.483, reach = 22.0, width = 16.0, shape = "circle" },
	["96192137769329"] = { name = "Gyokko Water Prison Vase Slap", cat = "bda", hitAt = 0.31, len = 0.833, reach = 14.0, width = 9.0, shape = "lane", isGrab = true, resp = "dodge" },
	["92287817572677"] = { name = "Heel Kick", cat = "bda", hitAt = 0.6, len = 1.35, reach = 18.0, width = 18.0, shape = "circle", groundOnly = true, resp = "dodge", multiHits = { 0.6, 0.85, 1.1 } },
	["125065486259545"] = { name = "Ice Buddha Anim", cat = "bda", hitAt = 0.95, len = 5.0, reach = 28.0, width = 28.0, shape = "circle" },
	["86095885131773"] = { name = "IceSpikeSlam", cat = "bda", hitAt = 0.55, len = 0.866, reach = 22.0, width = 22.0, shape = "circle", groundOnly = true },
	["107829535081168"] = { name = "Impact Wave", cat = "bda", hitAt = 0.5, len = 1.333, reach = 28.0, width = 12.0, shape = "ray", multiHits = { 0.5, 0.94 } },
	["126698916596934"] = { name = "IndividualObiAttack2", cat = "bda", hitAt = 0.78, len = 0.983, reach = 20.0, width = 9.0, shape = "lane" },
	["75283470829254"] = { name = "IndividualObiAttack3", cat = "bda", hitAt = 0.88, len = 1.083, reach = 20.0, width = 9.0, shape = "lane" },
	["121116125803094"] = { name = "Kick", cat = "bda", hitAt = 0.35, len = 0.666, reach = 12.0, width = 7.5, shape = "lane" },
	["74227261379993"] = { name = "LB Slam", cat = "bda", hitAt = 0.45, len = 1.25, reach = 20.0, width = 20.0, shape = "circle", groundOnly = true },
	["79719685315214"] = { name = "LB Windup", cat = "bda", hitAt = 0.22, len = 0.55, reach = 18.0, width = 12.0, shape = "lane" },
	["132484387104919"] = { name = "LateralWheel", cat = "bda", hitAt = 0.275, len = 2.033, reach = 16.0, width = 10.0, shape = "lane", multiHits = { 0.275, 0.658, 0.858, 1.025 } },
	["82406076046521"] = { name = "Leap Variant 2", cat = "bda", hitAt = 0.196, len = 0.516, reach = 16.0, width = 10.0, shape = "lane" },
	["84922410098078"] = { name = "LeapSmash", cat = "bda", hitAt = 0.98, len = 1.666, reach = 18.0, width = 18.0, shape = "circle", groundOnly = true },
	["102984298001397"] = { name = "Lightning Strike", cat = "bda", hitAt = 0.37, len = 0.75, reach = 24.0, width = 12.0, shape = "circle" },
	["93111251516718"] = { name = "LightningHook", cat = "bda", hitAt = 0.22, len = 1.649, reach = 26.0, width = 9.0, shape = "ray", multiHits = { 0.22, 1.22 } },
	["94328035844734"] = { name = "LungStrike", cat = "bda", hitAt = 0.4, len = 0.816, reach = 12.0, width = 7.5, shape = "lane" },
	["80031196851550"] = { name = "Muzan Claw", cat = "bda", hitAt = 0.36, len = 2.166, reach = 22.0, width = 12.0, shape = "lane", multiHits = { 0.36, 1.22, 1.55 } },
	["83590010173810"] = { name = "Muzan Counter Hit", cat = "bda", hitAt = 0.65, len = 3.466, reach = 18.0, width = 14.0, shape = "circle" },
	["85582895045861"] = { name = "Muzan Dash1", cat = "bda", hitAt = 0.17, len = 0.449, reach = 18.0, width = 9.0, shape = "lane" },
	["102065320127906"] = { name = "Muzan Dash2", cat = "bda", hitAt = 0.14, len = 0.516, reach = 18.0, width = 9.0, shape = "lane" },
	["89210108069119"] = { name = "Muzan Dash23", cat = "bda", hitAt = 0.26, len = 0.683, reach = 18.0, width = 9.0, shape = "lane" },
	["70372480060604"] = { name = "MuzanSlashes", cat = "bda", hitAt = 1.9, len = 3.016, reach = 22.0, width = 14.0, shape = "lane", multiHits = { 1.9, 2.65 } },
	["71565647889488"] = { name = "NewAkaza StartUp", cat = "bda", hitAt = 0.541, len = 0.916, reach = 16.0, width = 10.0, shape = "lane" },
	["110091496796760"] = { name = "ObiDash", cat = "bda", hitAt = 0.44, len = 1.766, reach = 22.0, width = 12.0, shape = "lane", multiHits = { 0.44, 0.98, 1.17 } },
	["112378817814076"] = { name = "ObiGroundStart", cat = "bda", hitAt = 0.4, len = 0.533, reach = 22.0, width = 16.0, shape = "circle", unparryable = true, guardbreak = true, resp = "dodge" },
	["81697554680433"] = { name = "One Inch Hit", cat = "bda", hitAt = 0.28, len = 2.383, reach = 14.0, width = 8.5, shape = "lane" },
	["135046069810851"] = { name = "Party Table", cat = "bda", hitAt = 0.26, len = 2.766, reach = 14.0, width = 14.0, shape = "circle", multiHits = { 0.26, 0.55, 1.55, 1.88, 2.22 } },
	["97011891366759"] = { name = "Party Table End", cat = "bda", hitAt = 0.22, len = 0.5, reach = 14.0, width = 14.0, shape = "circle" },
	["99103782008163"] = { name = "Party Table Spin", cat = "bda", hitAt = 0.2, len = 0.366, reach = 13.0, width = 13.0, shape = "circle" },
	["114249805809017"] = { name = "Party Table Start", cat = "bda", hitAt = 0.28, len = 0.466, reach = 13.0, width = 13.0, shape = "circle" },
	["90012386860338"] = { name = "Play Ball", cat = "bda", hitAt = 0.48, len = 1.483, reach = 40.0, width = 10.0, shape = "ray", multiHits = { 0.48, 0.84 } },
	["76719820881875"] = { name = "Poison Slash", cat = "bda", hitAt = 0.358, len = 0.566, reach = 16.0, width = 10.0, shape = "lane" },
	["98518915082836"] = { name = "ProjectileScratch1", cat = "bda", hitAt = 0.43, len = 0.85, reach = 26.0, width = 8.0, shape = "ray" },
	["127039387035082"] = { name = "ProjectileScratch2", cat = "bda", hitAt = 0.43, len = 0.85, reach = 26.0, width = 8.0, shape = "ray" },
	["81137095976478"] = { name = "PuppetControl1", cat = "bda", hitAt = 0.16, len = 0.75, reach = 28.0, width = 10.0, shape = "lockon", unparryable = true, resp = "dodge" },
	["109869827765373"] = { name = "PuppetControl2", cat = "bda", hitAt = 0.16, len = 0.75, reach = 28.0, width = 10.0, shape = "lockon", unparryable = true, resp = "dodge" },
	["132039842060223"] = { name = "PuppetControl3", cat = "bda", hitAt = 0.16, len = 0.75, reach = 28.0, width = 10.0, shape = "lockon", unparryable = true, resp = "dodge" },
	["133332604906270"] = { name = "Ravage Grab", cat = "bda", hitAt = 0.34, len = 1.166, reach = 14.0, width = 8.5, shape = "lane", isGrab = true, resp = "dodge" },
	["120940409913502"] = { name = "Reverse Defense Slash", cat = "bda", hitAt = 0.325, len = 1.0, reach = 16.0, width = 10.0, shape = "lane" },
	["131426833666901"] = { name = "Roar", cat = "bda", hitAt = 0.126, len = 0.3, reach = 18.0, width = 18.0, shape = "circle" },
	["127374399492278"] = { name = "RockSwipe", cat = "bda", hitAt = 0.2, len = 1.399, reach = 24.0, width = 10.0, shape = "ray", groundOnly = true, multiHits = { 0.2, 0.42, 0.64, 0.86 } },
	["73127850580237"] = { name = "SC Jump", cat = "bda", hitAt = 0.308, len = 2.333, reach = 16.0, width = 10.0, shape = "lane", multiHits = { 0.308, 0.525, 0.758 } },
	["109276407900412"] = { name = "Scratch1", cat = "bda", hitAt = 0.296, len = 0.8, reach = 12.0, width = 7.5, shape = "lane" },
	["116296922464690"] = { name = "Scratch2", cat = "bda", hitAt = 0.22, len = 0.8, reach = 12.0, width = 7.5, shape = "lane" },
	["123848808479074"] = { name = "ScytheGrab1", cat = "bda", hitAt = 0.35, len = 0.449, reach = 16.0, width = 8.5, shape = "lane", isGrab = true, resp = "dodge" },
	["80530019297468"] = { name = "ScytheGrab2", cat = "bda", hitAt = 0.28, len = 0.666, reach = 16.0, width = 8.5, shape = "lane", isGrab = true, resp = "dodge" },
	["76563517437609"] = { name = "ScytheGrab3", cat = "bda", hitAt = 0.21, len = 2.816, reach = 18.0, width = 12.0, shape = "lane", isGrab = true, resp = "dodge", multiHits = { 0.21, 0.61 } },
	["108340919515695"] = { name = "Shadow Strike", cat = "bda", hitAt = 0.44, len = 0.833, reach = 19.0, width = 10.0, shape = "lane", unparryable = true, resp = "dodge" },
	["88592438513905"] = { name = "Sixfold Temari", cat = "bda", hitAt = 0.53, len = 2.333, reach = 42.0, width = 10.0, shape = "ray", multiHits = { 0.53, 0.77, 0.97, 1.2, 1.43, 2.03 } },
	["101870610141984"] = { name = "Slash 1", cat = "bda", hitAt = 0.325, len = 1.133, reach = 16.0, width = 10.0, shape = "lane" },
	["102615007314288"] = { name = "Slash 2", cat = "bda", hitAt = 0.292, len = 0.85, reach = 16.0, width = 10.0, shape = "lane" },
	["138133917741924"] = { name = "Slash 3", cat = "bda", hitAt = 0.283, len = 0.833, reach = 16.0, width = 10.0, shape = "lane" },
	["127290951140901"] = { name = "Slash 4", cat = "bda", hitAt = 0.317, len = 0.699, reach = 16.0, width = 10.0, shape = "lane" },
	["102283623024106"] = { name = "SlayerDash", cat = "bda", hitAt = 0.208, len = 1.0, reach = 16.0, width = 10.0, shape = "lane" },
	["83663416771947"] = { name = "Smash", cat = "bda", hitAt = 0.42, len = 1.0, reach = 16.0, width = 16.0, shape = "circle", groundOnly = true },
	["82803399988810"] = { name = "Smash Flipped", cat = "bda", hitAt = 0.42, len = 1.0, reach = 16.0, width = 16.0, shape = "circle", groundOnly = true },
	["78240886247144"] = { name = "Snap", cat = "bda", hitAt = 0.25, len = 0.3, reach = 16.0, width = 10.0, shape = "lane" },
	["130960537735893"] = { name = "SpearProjection", cat = "bda", hitAt = 0.44, len = 3.466, reach = 24.0, width = 10.0, shape = "ray", multiHits = { 0.44, 1.34, 2.05, 2.7 } },
	["75481590136426"] = { name = "Spike360", cat = "bda", hitAt = 0.4, len = 1.566, reach = 20.0, width = 20.0, shape = "circle", multiHits = { 0.4, 0.72, 1.04, 1.27 } },
	["89306245902056"] = { name = "SpikeDoubleJump", cat = "bda", hitAt = 0.62, len = 1.899, reach = 22.0, width = 22.0, shape = "circle", groundOnly = true, multiHits = { 0.62, 1.6 } },
	["115259901404801"] = { name = "SpikeNew", cat = "bda", hitAt = 0.62, len = 1.899, reach = 20.0, width = 16.0, shape = "circle", multiHits = { 0.62, 1.6 } },
	["76359238226317"] = { name = "SpikeNew2", cat = "bda", hitAt = 0.4, len = 1.566, reach = 20.0, width = 20.0, shape = "circle", multiHits = { 0.4, 0.72, 1.04, 1.27 } },
	["100586020013629"] = { name = "SpikeSlam", cat = "bda", hitAt = 0.37, len = 1.133, reach = 20.0, width = 20.0, shape = "circle", groundOnly = true },
	["112450785233654"] = { name = "Spinning Kick", cat = "bda", hitAt = 0.5, len = 1.6, reach = 14.0, width = 9.0, shape = "lane", multiHits = { 0.5, 0.7, 0.9 } },
	["98833882792583"] = { name = "Spinning Kick 2", cat = "bda", hitAt = 0.28, len = 1.283, reach = 14.0, width = 9.0, shape = "lane", multiHits = { 0.28, 0.58 } },
	["96664181460197"] = { name = "StaffAttack1", cat = "bda", hitAt = 0.64, len = 2.4, reach = 20.0, width = 11.0, shape = "lane" },
	["89673009244062"] = { name = "StaffAttack2", cat = "bda", hitAt = 0.98, len = 1.6, reach = 22.0, width = 12.0, shape = "lane" },
	["88935990891461"] = { name = "String Swipe", cat = "bda", hitAt = 0.58, len = 1.149, reach = 22.0, width = 12.0, shape = "cone", coneHalfDeg = 45 },
	["73843515458798"] = { name = "Surf Slash", cat = "bda", hitAt = 0.55, len = 1.666, reach = 16.0, width = 10.0, shape = "lane" },
	["84502188551601"] = { name = "SwampDiveUppercut", cat = "bda", hitAt = 0.35, len = 1.25, reach = 15.0, width = 11.0, shape = "circle" },
	["105194802958536"] = { name = "Sweep1", cat = "bda", hitAt = 0.391, len = 0.833, reach = 16.0, width = 10.0, shape = "lane" },
	["137833605474742"] = { name = "Sweep2", cat = "bda", hitAt = 0.308, len = 0.833, reach = 16.0, width = 10.0, shape = "lane" },
	["113266577472054"] = { name = "Sweep3", cat = "bda", hitAt = 0.299, len = 0.833, reach = 16.0, width = 10.0, shape = "lane" },
	["91385431699352"] = { name = "Temari Barrage", cat = "bda", hitAt = 0.39, len = 3.333, reach = 34.0, width = 12.0, shape = "ray", multiHits = { 0.39, 0.77, 1.02, 1.27, 1.54, 1.94 } },
	["86782456581696"] = { name = "TentacleWriggle", cat = "bda", hitAt = 0.833, len = 3.333, reach = 16.0, width = 10.0, shape = "lane" },
	["80539941713416"] = { name = "Throat Slice User", cat = "bda", hitAt = 0.66, len = 1.733, reach = 20.0, width = 10.0, shape = "lane", multiHits = { 0.66, 1.02 } },
	["79559337510749"] = { name = "Tornado Swing", cat = "bda", hitAt = 0.841, len = 1.333, reach = 16.0, width = 10.0, shape = "lane" },
	["102459533237925"] = { name = "TrainerKarateChop", cat = "bda", hitAt = 0.245, len = 1.25, reach = 16.0, width = 10.0, shape = "lane" },
	["103587528161545"] = { name = "ViolentDragCast", cat = "bda", hitAt = 0.54, len = 1.216, reach = 16.0, width = 9.0, shape = "lane", isGrab = true, resp = "dodge" },
	["117710302763643"] = { name = "WeepingSpears", cat = "bda", hitAt = 0.8, len = 1.216, reach = 22.0, width = 11.0, shape = "lane" },
	["96442441824733"] = { name = "Widespread Strikes User", cat = "bda", hitAt = 0.55, len = 10.233, reach = 22.0, width = 16.0, shape = "circle", multiHits = { 0.55, 1.25, 2.0, 4.75, 5.67, 6.42, 6.8, 7.5 } },
	["105655087986308"] = { name = "Wind Swipes", cat = "bda", hitAt = 0.36, len = 1.833, reach = 24.0, width = 12.0, shape = "cone", coneHalfDeg = 45, multiHits = { 0.36, 0.74, 1.38 } },
	["139279913081225"] = { name = "WindBall", cat = "bda", hitAt = 0.38, len = 0.833, reach = 28.0, width = 12.0, shape = "ray" },
	["77366085377034"] = { name = "WingRushStartUp", cat = "bda", hitAt = 0.34, len = 1.966, reach = 20.0, width = 10.0, shape = "lane", isGrab = true, resp = "dodge" },
	["77789684089255"] = { name = "Wings of Freedom", cat = "bda", hitAt = 1.52, len = 2.983, reach = 26.0, width = 26.0, shape = "circle" },
	["72902517960472"] = { name = "Slamdown", cat = "bda", hitAt = 0.24, len = 0.716, reach = 16.0, width = 16.0, shape = "circle", groundOnly = true },
	["92536588780407"] = { name = "Wolf Attack1", cat = "bda", hitAt = 0.347, len = 1.066, reach = 13.0, width = 8.0, shape = "lane" },
	["120438173076395"] = { name = "Wolf Attack2", cat = "bda", hitAt = 0.196, len = 0.733, reach = 13.0, width = 8.0, shape = "lane" },
	["106774438308060"] = { name = "Dragons 1 Shoot", cat = "boss", hitAt = 0.816, len = 1.166, reach = 34.0, width = 10.0, shape = "ray" },
	["100251282199322"] = { name = "Dragons 2 Shoot", cat = "boss", hitAt = 0.816, len = 1.166, reach = 34.0, width = 10.0, shape = "ray" },
	["70796604000746"] = { name = "Dragons 3 Shoot", cat = "boss", hitAt = 0.816, len = 1.166, reach = 34.0, width = 10.0, shape = "ray" },
	["130661806252932"] = { name = "Dragons 4 Shoot", cat = "boss", hitAt = 0.816, len = 1.166, reach = 34.0, width = 10.0, shape = "ray" },
	["123919527640049"] = { name = "Dream Demon Hand Beam Left", cat = "boss", hitAt = 1.47, len = 1.5, reach = 55.0, width = 18.0, shape = "ray" },
	["78576370662388"] = { name = "Dream Demon Hand Beam Right", cat = "boss", hitAt = 1.47, len = 1.5, reach = 55.0, width = 18.0, shape = "ray" },
	["134431430883415"] = { name = "Dream Demon Hand Punches", cat = "boss", hitAt = 1.15, len = 2.783, reach = 42.0, width = 28.0, shape = "cone", coneHalfDeg = 60, multiHits = { 1.15, 1.6 } },
	["81144829940052"] = { name = "Dream Demon Hand Smacks", cat = "boss", hitAt = 2.25, len = 3.733, reach = 44.0, width = 32.0, shape = "circle" },
	["96695102209119"] = { name = "Dream Demon Hand Spears", cat = "boss", hitAt = 1.65, len = 2.666, reach = 45.0, width = 45.0, shape = "circle", groundOnly = true },
	["106014426401418"] = { name = "Enmu Hand_Beam_Left", cat = "boss", hitAt = 1.47, len = 1.5, reach = 55.0, width = 18.0, shape = "ray" },
	["137898438550326"] = { name = "Enmu Hand_Beam_Right", cat = "boss", hitAt = 1.47, len = 1.5, reach = 55.0, width = 18.0, shape = "ray" },
	["74774474164267"] = { name = "Enmu Hand_Punches", cat = "boss", hitAt = 1.15, len = 2.783, reach = 42.0, width = 28.0, shape = "cone", coneHalfDeg = 60, multiHits = { 1.15, 1.6 } },
	["80936095453676"] = { name = "Enmu Hand_Smacks", cat = "boss", hitAt = 2.25, len = 3.733, reach = 44.0, width = 32.0, shape = "circle" },
	["103364249461623"] = { name = "Enmu Hand_Spears", cat = "boss", hitAt = 1.65, len = 2.666, reach = 45.0, width = 45.0, shape = "circle", groundOnly = true },
	["103544484195738"] = { name = "Enmu Tentacle_Spawn", cat = "boss", hitAt = 0.35, len = 2.0, reach = 18.0, width = 18.0, shape = "circle", groundOnly = true },
	["88169450522439"] = { name = "FX Yoriichi_Doll 3 Slash Animation", cat = "boss", hitAt = 0.458, len = 2.166, reach = 20.0, width = 12.0, shape = "lane" },
	["79235217320719"] = { name = "FX Yoriichi_Doll Surround Slash Animation", cat = "boss", hitAt = 0.558, len = 0.916, reach = 22.0, width = 22.0, shape = "circle" },
	["117660180553654"] = { name = "FX Yoriichi_Doll Tornado Slash Animation", cat = "boss", hitAt = 1.075, len = 2.0, reach = 22.0, width = 22.0, shape = "circle" },
	["77342586454625"] = { name = "Gear Third", cat = "boss", hitAt = 1.26, len = 2.416, reach = 22.0, width = 14.0, shape = "lane" },
	["80508644818076"] = { name = "Hakari", cat = "boss", hitAt = 0.36, len = 1.25, reach = 18.0, width = 12.0, shape = "lane", multiHits = { 0.36, 0.7 } },
	["88615677075081"] = { name = "HakariRock", cat = "boss", hitAt = 0.72, len = 2.483, reach = 22.0, width = 12.0, shape = "ray" },
	["130052597440660"] = { name = "KokushiboMove", cat = "boss", hitAt = 1.28, len = 2.833, reach = 32.0, width = 14.0, shape = "cone", coneHalfDeg = 50, multiHits = { 1.28, 1.68, 2.12 } },
	["131778264503196"] = { name = "Red Roc", cat = "boss", hitAt = 2.2, len = 3.833, reach = 24.0, width = 14.0, shape = "lane" },
	["92133810672065"] = { name = "TanjiroBarrage", cat = "boss", hitAt = 1.34, len = 2.822, reach = 18.0, width = 11.0, shape = "lane", multiHits = { 1.34, 1.54, 1.9, 2.45 } },
	["116824601452599"] = { name = "Yoriichi_Doll Surround_Slash", cat = "boss", hitAt = 0.34, len = 0.916, reach = 20.0, width = 20.0, shape = "circle", multiHits = { 0.34, 0.62 } },
	["82359581527365"] = { name = "Yoriichi_Doll Tornado_Slash", cat = "boss", hitAt = 0.45, len = 2.0, reach = 22.0, width = 22.0, shape = "circle" },
	["102252089279193"] = { name = "Yoriichi_Doll Triple_Slash", cat = "boss", hitAt = 0.45, len = 2.166, reach = 18.0, width = 10.0, shape = "lane", multiHits = { 0.45, 0.85, 1.24, 1.72 } },
	["88619624852658"] = { name = "Beast Initiate", cat = "breathing", hitAt = 0.26, len = 0.583, reach = 18.0, width = 10.0, shape = "lane", isGrab = true, resp = "dodge" },
	["89794269701587"] = { name = "Beast Saw", cat = "breathing", hitAt = 0.58, len = 5.316, reach = 16.0, width = 16.0, shape = "circle", multiHits = { 0.58, 1.0, 1.45, 2.33, 3.0, 3.58, 4.25 } },
	["81141273169812"] = { name = "Bisection", cat = "breathing", hitAt = 0.205, len = 0.983, reach = 13.9, width = 9.4, shape = "lane", weaponScale = true },
	["120798496842118"] = { name = "Blade Screen", cat = "breathing", hitAt = 0.338, len = 1.149, reach = 11.4, width = 9.4, shape = "lane", weaponScale = true },
	["118184796138330"] = { name = "BreathlessFeast", cat = "breathing", hitAt = 0.36, len = 0.8, reach = 13.0, width = 8.0, shape = "lane", isGrab = true, resp = "dodge" },
	["134968671761863"] = { name = "BreathlessGrabStartUp", cat = "breathing", hitAt = 0.42, len = 0.8, reach = 14.0, width = 8.5, shape = "lane", isGrab = true, resp = "dodge" },
	["107645984826464"] = { name = "BreathlessShoot1", cat = "breathing", hitAt = 0.38, len = 0.683, reach = 28.0, width = 8.0, shape = "cone", coneHalfDeg = 28 },
	["94549400654736"] = { name = "BreathlessShoot2", cat = "breathing", hitAt = 0.42, len = 0.666, reach = 28.0, width = 8.0, shape = "cone", coneHalfDeg = 28 },
	["110463530377535"] = { name = "Charged Strike", cat = "breathing", hitAt = 0.6, len = 1.149, reach = 11.4, width = 9.4, shape = "lane", unparryable = true, guardbreak = true, blockable = false, resp = "dodge", weaponScale = true },
	["89817371365365"] = { name = "Cleave", cat = "breathing", hitAt = 0.320, len = 0.983, reach = 14.8, width = 10.1, shape = "lane", weaponScale = true },
	["92506149922959"] = { name = "Constant Flux Attack", cat = "breathing", hitAt = 0.45, len = 4.0, reach = 22.0, width = 12.0, shape = "lane", multiHits = { 0.45, 0.77, 1.22, 1.94, 3.44 } },
	["90911407805938"] = { name = "Constant Flux Trigger", cat = "breathing", hitAt = 0.82, len = 1.566, reach = 22.0, width = 11.0, shape = "lane" },
	["137849748189124"] = { name = "Dashing Draw", cat = "breathing", hitAt = 0.567, len = 0.983, reach = 19.6, width = 14.0, shape = "lane", weaponScale = true },
	["86538140927802"] = { name = "Dashing Strike", cat = "breathing", hitAt = 0.554, len = 0.983, reach = 14.2, width = 9.6, shape = "lane", weaponScale = true },
	["93668794419491"] = { name = "Dashing Vertical Strike", cat = "breathing", hitAt = 0.542, len = 0.983, reach = 14.8, width = 10.1, shape = "lane", weaponScale = true },
	["118385876741193"] = { name = "Deflecting Slash", cat = "breathing", hitAt = 0.276, len = 1.0, reach = 10.4, width = 8.6, shape = "lane", weaponScale = true },
	["135126991448456"] = { name = "Fancy Draw", cat = "breathing", hitAt = 0.422, len = 0.983, reach = 14.8, width = 10.1, shape = "lane", weaponScale = true },
	["121892521405281"] = { name = "Slash", cat = "breathing", hitAt = 0.14, len = 0.733, reach = 18.0, width = 10.0, shape = "lane" },
	["119123536369877"] = { name = "FlameUltimate", cat = "breathing", hitAt = 1.18, len = 1.666, reach = 24.0, width = 14.0, shape = "lane", guardbreak = true, resp = "dodge" },
	["73411127351583"] = { name = "FlowerStrike", cat = "breathing", hitAt = 0.22, len = 0.816, reach = 16.0, width = 9.0, shape = "lane" },
	["107694643687594"] = { name = "GunBash", cat = "breathing", hitAt = 0.3, len = 0.55, reach = 11.5, width = 7.5, shape = "lane" },
	["70850582197552"] = { name = "Horizontal Cut", cat = "breathing", hitAt = 0.414, len = 0.983, reach = 11.4, width = 9.4, shape = "lane", weaponScale = true },
	["112042992590979"] = { name = "Insect Super", cat = "breathing", hitAt = 0.75, len = 5.766, reach = 20.0, width = 10.0, shape = "lane", multiHits = { 0.75, 1.47, 1.74, 2.0, 2.27, 2.55, 2.8, 3.39 } },
	["81142631458201"] = { name = "InsectUltimate", cat = "breathing", hitAt = 1.95, len = 5.983, reach = 22.0, width = 12.0, shape = "lane" },
	["94974349145857"] = { name = "Leap Cut", cat = "breathing", hitAt = 0.525, len = 1.149, reach = 19.6, width = 14.0, shape = "lane", weaponScale = true },
	["83954113772334"] = { name = "Left Ascending Slash", cat = "breathing", hitAt = 0.279, len = 0.766, reach = 10.4, width = 8.6, shape = "lane", weaponScale = true },
	["92483985212649"] = { name = "Left Blade Sweep", cat = "breathing", hitAt = 0.405, len = 0.983, reach = 12.3, width = 10.1, shape = "lane", weaponScale = true },
	["124081542432422"] = { name = "Log Throw", cat = "breathing", hitAt = 1.1, len = 1.983, reach = 45.0, width = 9.0, shape = "ray" },
	["73300071471229"] = { name = "Low Sweep", cat = "breathing", hitAt = 0.344, len = 0.983, reach = 11.4, width = 9.4, shape = "lane", weaponScale = true },
	["93425934290786"] = { name = "MistCounter", cat = "breathing", hitAt = 0.78, len = 5.066, reach = 18.0, width = 14.0, shape = "circle", multiHits = { 0.78, 1.12, 1.58, 2.3, 3.18 } },
	["131437321411676"] = { name = "MistCounter_2", cat = "breathing", hitAt = 0.78, len = 2.983, reach = 18.0, width = 14.0, shape = "circle", multiHits = { 0.78, 1.07, 1.32, 1.57, 1.82, 2.32, 2.57 } },
	["83271627029817"] = { name = "PuncturingStab", cat = "breathing", hitAt = 0.29, len = 0.566, reach = 14.0, width = 7.0, shape = "lane" },
	["109862351425934"] = { name = "Razor Slash", cat = "breathing", hitAt = 0.379, len = 0.983, reach = 11.4, width = 9.4, shape = "lane", weaponScale = true },
	["77377502968818"] = { name = "Reverse Deflecting Slash", cat = "breathing", hitAt = 0.281, len = 1.0, reach = 10.4, width = 8.6, shape = "lane", weaponScale = true },
	["122967157784719"] = { name = "Right Ascending Slash", cat = "breathing", hitAt = 0.300, len = 0.766, reach = 10.4, width = 8.6, shape = "lane", weaponScale = true },
	["72522149225706"] = { name = "Right Blade Sweep", cat = "breathing", hitAt = 0.366, len = 0.983, reach = 12.3, width = 10.1, shape = "lane", weaponScale = true },
	["100436114818064"] = { name = "Rising Vertical Slash", cat = "breathing", hitAt = 0.240, len = 0.983, reach = 11.4, width = 9.4, shape = "lane", weaponScale = true },
	["72320572966654"] = { name = "Shifting Thrust", cat = "breathing", hitAt = 0.300, len = 0.983, reach = 13.9, width = 9.4, shape = "lane", weaponScale = true },
	["116634767170748"] = { name = "Skyscraper", cat = "breathing", hitAt = 0.28, len = 0.75, reach = 14.2, width = 11.7, shape = "lane", weaponScale = true },
	["126671933936816"] = { name = "StoneUlt1", cat = "breathing", hitAt = 0.66, len = 1.166, reach = 22.0, width = 12.0, shape = "lane" },
	["78261294631140"] = { name = "StoneUlt2", cat = "breathing", hitAt = 0.28, len = 0.666, reach = 20.0, width = 12.0, shape = "lane" },
	["113851423559354"] = { name = "StoneUlt3", cat = "breathing", hitAt = 1.65, len = 2.549, reach = 24.0, width = 24.0, shape = "circle", guardbreak = true, resp = "dodge" },
	["85283772458880"] = { name = "String Performance, Bursting Bloom Attack", cat = "breathing", hitAt = 0.54, len = 1.049, reach = 20.0, width = 14.0, shape = "circle" },
	["71957187089045"] = { name = "String Performance, Bursting Bloom Startup", cat = "breathing", hitAt = 0.45, len = 0.816, reach = 20.0, width = 12.0, shape = "lane" },
	["110459686571998"] = { name = "Surface Slash", cat = "breathing", hitAt = 0.542, len = 0.983, reach = 16.8, width = 11.7, shape = "lane", weaponScale = true },
	["110295561450800"] = { name = "Thrust", cat = "breathing", hitAt = 0.329, len = 0.983, reach = 12.3, width = 10.1, shape = "lane", weaponScale = true },
	["75626377405623"] = { name = "Thunderclap and Flash", cat = "breathing", hitAt = 0.68, len = 1.666, reach = 38.0, width = 11.0, shape = "ray", multiHits = { 0.68, 1.3 } },
	["92450137405039"] = { name = "Vertical Slash", cat = "breathing", hitAt = 0.35, len = 0.983, reach = 11.4, width = 9.4, shape = "lane", weaponScale = true },
	["92022596098087"] = { name = "Water Dragon Attack", cat = "breathing", hitAt = 2.52, len = 3.666, reach = 26.0, width = 14.0, shape = "lane" },
	["95201557692619"] = { name = "Water Dragon Trigger", cat = "breathing", hitAt = 1.2, len = 1.566, reach = 24.0, width = 12.0, shape = "lane" },
	["96650971986904"] = { name = "Wheelcut", cat = "breathing", hitAt = 0.187, len = 0.866, reach = 16.8, width = 11.7, shape = "lane", weaponScale = true, multiHits = { 0.187, 0.297, 0.407, 0.517 } },
	["134511187868427"] = { name = "Whirling Rising Slash", cat = "breathing", hitAt = 0.315, len = 0.983, reach = 16.8, width = 11.7, shape = "lane", weaponScale = true },
	["102228076842817"] = { name = "Axe and Flail: 360° Slash", cat = "breathing", hitAt = 0.325, len = 1.166, reach = 23.1, width = 14.8, shape = "circle" },
	["102034180660717"] = { name = "Axe and Flail: Bisection", cat = "breathing", hitAt = 0.200, len = 1.0, reach = 20.7, width = 14.3, shape = "lane" },
	["136209992367906"] = { name = "Axe and Flail: Blade Screen", cat = "breathing", hitAt = 0.338, len = 1.0, reach = 18.2, width = 14.3, shape = "lane" },
	["84790596028656"] = { name = "Axe and Flail: Charged Strike", cat = "breathing", hitAt = 0.72, len = 1.5, reach = 18.2, width = 14.3, shape = "lane", unparryable = true, guardbreak = true, blockable = false, resp = "dodge" },
	["78549063320103"] = { name = "Axe and Flail: Cleave", cat = "breathing", hitAt = 0.320, len = 1.166, reach = 22.2, width = 15.4, shape = "lane" },
	["95133925911240"] = { name = "Axe and Flail: Dashing Draw", cat = "breathing", hitAt = 0.567, len = 1.016, reach = 29.8, width = 21.4, shape = "lane" },
	["124068894263063"] = { name = "Axe and Flail: Dashing Strike", cat = "breathing", hitAt = 0.552, len = 1.333, reach = 21.2, width = 14.6, shape = "lane" },
	["126605606669012"] = { name = "Axe and Flail: Dashing Vertical Strike", cat = "breathing", hitAt = 0.32, len = 1.0, reach = 22.2, width = 15.4, shape = "lane" },
	["116596541271857"] = { name = "Axe and Flail: Deflecting Slash", cat = "breathing", hitAt = 0.276, len = 1.0, reach = 16.7, width = 13.1, shape = "lane" },
	["121030390212655"] = { name = "Axe and Flail: Fancy Draw", cat = "breathing", hitAt = 0.426, len = 1.0, reach = 22.2, width = 15.4, shape = "lane" },
	["120878668112112"] = { name = "Axe and Flail: Horizontal Cut", cat = "breathing", hitAt = 0.414, len = 1.149, reach = 18.2, width = 14.3, shape = "lane" },
	["119377552211100"] = { name = "Axe and Flail: Leap Cut", cat = "breathing", hitAt = 0.525, len = 1.366, reach = 29.8, width = 21.4, shape = "lane" },
	["73869668635578"] = { name = "Axe and Flail: Left Ascending Slash", cat = "breathing", hitAt = 0.267, len = 0.75, reach = 16.7, width = 13.1, shape = "lane" },
	["103235478978957"] = { name = "Axe and Flail: Left Blade Sweep", cat = "breathing", hitAt = 0.405, len = 1.016, reach = 19.7, width = 15.4, shape = "lane" },
	["99754666846218"] = { name = "Axe and Flail: Low Sweep", cat = "breathing", hitAt = 0.344, len = 1.0, reach = 18.2, width = 14.3, shape = "lane" },
	["123174663833735"] = { name = "Axe and Flail: Razor Slash", cat = "breathing", hitAt = 0.388, len = 1.016, reach = 18.2, width = 14.3, shape = "lane" },
	["75600176467906"] = { name = "Axe and Flail: Reverse Deflecting Slash", cat = "breathing", hitAt = 0.271, len = 1.0, reach = 16.7, width = 13.1, shape = "lane" },
	["123366598899761"] = { name = "Axe and Flail: Right Ascending Slash", cat = "breathing", hitAt = 0.300, len = 0.75, reach = 16.7, width = 13.1, shape = "lane" },
	["106561048957795"] = { name = "Axe and Flail: Right Blade Sweep", cat = "breathing", hitAt = 0.357, len = 1.0, reach = 19.7, width = 15.4, shape = "lane" },
	["133808293054177"] = { name = "Axe and Flail: Rising Vertical Slash", cat = "breathing", hitAt = 0.240, len = 1.0, reach = 18.2, width = 14.3, shape = "lane" },
	["78571525189903"] = { name = "Axe and Flail: Shifting Thrust", cat = "breathing", hitAt = 0.300, len = 1.0, reach = 20.7, width = 14.3, shape = "lane" },
	["101376356487138"] = { name = "Axe and Flail: Skyscraper", cat = "breathing", hitAt = 0.28, len = 1.0, reach = 22.8, width = 17.8, shape = "lane" },
	["92637237945434"] = { name = "Axe and Flail: Surface Slash", cat = "breathing", hitAt = 0.542, len = 1.216, reach = 25.3, width = 17.8, shape = "lane" },
	["112409007112838"] = { name = "Axe and Flail: Thrust", cat = "breathing", hitAt = 0.329, len = 1.0, reach = 19.7, width = 15.4, shape = "lane" },
	["80024788239977"] = { name = "Axe and Flail: Vertical Slash", cat = "breathing", hitAt = 0.35, len = 1.166, reach = 18.2, width = 14.3, shape = "lane" },
	["73848868615467"] = { name = "Axe and Flail: Wheelcut", cat = "breathing", hitAt = 0.187, len = 1.666, reach = 25.3, width = 17.8, shape = "lane", multiHits = { 0.187, 0.297, 0.407, 0.517 } },
	["83430322556601"] = { name = "Axe and Flail: Whirling Rising Slash", cat = "breathing", hitAt = 0.315, len = 0.85, reach = 25.3, width = 17.8, shape = "lane" },
	["138006268699237"] = { name = "Dual Katanas: 360° Slash", cat = "breathing", hitAt = 0.325, len = 1.066, reach = 14.7, width = 9.5, shape = "circle" },
	["94875958382680"] = { name = "Dual Katanas: Bisection", cat = "breathing", hitAt = 0.200, len = 0.983, reach = 14.1, width = 9.1, shape = "lane" },
	["132752614630493"] = { name = "Dual Katanas: Blade Screen", cat = "breathing", hitAt = 0.323, len = 1.149, reach = 11.6, width = 9.1, shape = "lane" },
	["78276636693839"] = { name = "Dual Katanas: Charged Strike", cat = "breathing", hitAt = 0.6, len = 1.149, reach = 11.6, width = 9.1, shape = "lane", unparryable = true, guardbreak = true, blockable = false, resp = "dodge" },
	["92533536977293"] = { name = "Dual Katanas: Cleave", cat = "breathing", hitAt = 0.320, len = 0.983, reach = 15.1, width = 9.8, shape = "lane" },
	["105864439668467"] = { name = "Dual Katanas: Crosscut", cat = "breathing", hitAt = 0.625, len = 0.833, reach = 14.7, width = 9.5, shape = "lane" },
	["116351523989705"] = { name = "Dual Katanas: Dashing Draw", cat = "breathing", hitAt = 0.567, len = 0.983, reach = 19.9, width = 13.6, shape = "lane" },
	["112945367118544"] = { name = "Dual Katanas: Dashing Strike", cat = "breathing", hitAt = 0.613, len = 0.983, reach = 14.4, width = 9.3, shape = "lane" },
	["139566551106205"] = { name = "Dual Katanas: Dashing Vertical Strike", cat = "breathing", hitAt = 0.337, len = 0.983, reach = 15.1, width = 9.8, shape = "lane" },
	["85621954061666"] = { name = "Dual Katanas: Deflecting Slash", cat = "breathing", hitAt = 0.276, len = 1.0, reach = 10.6, width = 8.3, shape = "lane" },
	["97663328200199"] = { name = "Dual Katanas: Fancy Draw", cat = "breathing", hitAt = 0.426, len = 0.983, reach = 15.1, width = 9.8, shape = "lane" },
	["127889462510427"] = { name = "Dual Katanas: Horizontal Cut", cat = "breathing", hitAt = 0.426, len = 0.983, reach = 11.6, width = 9.1, shape = "lane" },
	["93502856786121"] = { name = "Dual Katanas: LateralWheel", cat = "breathing", hitAt = 0.658, len = 2.033, reach = 14.7, width = 9.5, shape = "lane" },
	["128496462597825"] = { name = "Dual Katanas: Leap Cut", cat = "breathing", hitAt = 0.525, len = 1.149, reach = 19.9, width = 13.6, shape = "lane" },
	["72642790606502"] = { name = "Dual Katanas: Left Ascending Slash", cat = "breathing", hitAt = 0.267, len = 0.766, reach = 10.6, width = 8.3, shape = "lane" },
	["123489467717732"] = { name = "Dual Katanas: Left Blade Sweep", cat = "breathing", hitAt = 0.405, len = 1.0, reach = 12.6, width = 9.8, shape = "lane" },
	["88296764957898"] = { name = "Dual Katanas: Low Sweep", cat = "breathing", hitAt = 0.344, len = 1.0, reach = 11.6, width = 9.1, shape = "lane" },
	["129979814269477"] = { name = "Dual Katanas: Razor Slash", cat = "breathing", hitAt = 0.388, len = 0.983, reach = 11.6, width = 9.1, shape = "lane" },
	["105055975605365"] = { name = "Dual Katanas: Reverse Deflecting Slash", cat = "breathing", hitAt = 0.271, len = 1.0, reach = 10.6, width = 8.3, shape = "lane" },
	["118458817131541"] = { name = "Dual Katanas: Right Ascending Slash", cat = "breathing", hitAt = 0.298, len = 0.766, reach = 10.6, width = 8.3, shape = "lane" },
	["83477095064393"] = { name = "Dual Katanas: Right Blade Sweep", cat = "breathing", hitAt = 0.357, len = 0.983, reach = 12.6, width = 9.8, shape = "lane" },
	["109723145745607"] = { name = "Dual Katanas: Rising Vertical Slash", cat = "breathing", hitAt = 0.240, len = 0.983, reach = 11.6, width = 9.1, shape = "lane" },
	["111262299858742"] = { name = "Dual Katanas: Shifting Thrust", cat = "breathing", hitAt = 0.300, len = 0.983, reach = 14.1, width = 9.1, shape = "lane" },
	["80812885747182"] = { name = "Dual Katanas: Surface Slash", cat = "breathing", hitAt = 0.525, len = 0.983, reach = 17.0, width = 11.3, shape = "lane" },
	["119743876975903"] = { name = "Dual Katanas: Thrust", cat = "breathing", hitAt = 0.329, len = 0.983, reach = 12.6, width = 9.8, shape = "lane" },
	["104594614993155"] = { name = "Dual Katanas: Vertical Slash", cat = "breathing", hitAt = 0.35, len = 0.983, reach = 11.6, width = 9.1, shape = "lane" },
	["102688228343773"] = { name = "Dual Katanas: Wheelcut", cat = "breathing", hitAt = 0.187, len = 0.866, reach = 17.0, width = 11.3, shape = "lane", multiHits = { 0.187, 0.297, 0.407, 0.517 } },
	["139827274631896"] = { name = "Dual Katanas: Whirling Rising Slash", cat = "breathing", hitAt = 0.315, len = 0.983, reach = 17.0, width = 11.3, shape = "lane" },
	["78347753088902"] = { name = "Whip Blade: 360° Slash", cat = "breathing", hitAt = 0.517, len = 1.166, reach = 23.8, width = 15.3, shape = "circle" },
	["89148937225339"] = { name = "Whip Blade: Bisection", cat = "breathing", hitAt = 0.200, len = 1.0, reach = 21.3, width = 14.7, shape = "lane" },
	["78984170407095"] = { name = "Whip Blade: Blade Screen", cat = "breathing", hitAt = 0.338, len = 1.166, reach = 18.8, width = 14.7, shape = "lane" },
	["93768214650846"] = { name = "Whip Blade: Charged Strike", cat = "breathing", hitAt = 0.6, len = 1.333, reach = 18.8, width = 14.7, shape = "lane", unparryable = true, guardbreak = true, blockable = false, resp = "dodge" },
	["100430706050141"] = { name = "Whip Blade: Cleave", cat = "breathing", hitAt = 0.320, len = 1.0, reach = 22.8, width = 15.9, shape = "lane" },
	["119133808259426"] = { name = "Whip Blade: Crosscut", cat = "breathing", hitAt = 0.641, len = 0.833, reach = 23.8, width = 15.3, shape = "lane" },
	["76726735762666"] = { name = "Whip Blade: Dashing Draw", cat = "breathing", hitAt = 0.567, len = 1.0, reach = 30.7, width = 22.0, shape = "lane" },
	["80501132033501"] = { name = "Whip Blade: Dashing Strike", cat = "breathing", hitAt = 0.552, len = 1.666, reach = 21.7, width = 15.1, shape = "lane" },
	["139452747541837"] = { name = "Whip Blade: Dashing Vertical Strike", cat = "breathing", hitAt = 0.2, len = 1.0, reach = 22.8, width = 15.9, shape = "lane" },
	["137443115523738"] = { name = "Whip Blade: Deflecting Slash", cat = "breathing", hitAt = 0.276, len = 1.0, reach = 17.2, width = 13.5, shape = "lane" },
	["76288603637672"] = { name = "Whip Blade: Fancy Draw", cat = "breathing", hitAt = 0.426, len = 1.0, reach = 22.8, width = 15.9, shape = "lane" },
	["126984020707739"] = { name = "Whip Blade: Horizontal Cut", cat = "breathing", hitAt = 0.414, len = 1.0, reach = 18.8, width = 14.7, shape = "lane" },
	["135183753909148"] = { name = "Whip Blade: LateralWheel", cat = "breathing", hitAt = 0.675, len = 2.033, reach = 23.8, width = 15.3, shape = "lane" },
	["114187419844994"] = { name = "Whip Blade: Leap Cut", cat = "breathing", hitAt = 0.525, len = 1.666, reach = 30.7, width = 22.0, shape = "lane" },
	["135873959411814"] = { name = "Whip Blade: Left Ascending Slash", cat = "breathing", hitAt = 0.267, len = 0.75, reach = 17.2, width = 13.5, shape = "lane" },
	["97931451183476"] = { name = "Whip Blade: Left Blade Sweep", cat = "breathing", hitAt = 0.405, len = 1.0, reach = 20.3, width = 15.9, shape = "lane" },
	["100515622257002"] = { name = "Whip Blade: Low Sweep", cat = "breathing", hitAt = 0.344, len = 1.0, reach = 18.8, width = 14.7, shape = "lane" },
	["93606523254327"] = { name = "Whip Blade: Razor Slash", cat = "breathing", hitAt = 0.388, len = 1.0, reach = 18.8, width = 14.7, shape = "lane" },
	["111643235450282"] = { name = "Whip Blade: Reverse Deflecting Slash", cat = "breathing", hitAt = 0.271, len = 1.0, reach = 17.2, width = 13.5, shape = "lane" },
	["122351283248619"] = { name = "Whip Blade: Right Ascending Slash", cat = "breathing", hitAt = 0.300, len = 0.75, reach = 17.2, width = 13.5, shape = "lane" },
	["108901078044840"] = { name = "Whip Blade: Right Blade Sweep", cat = "breathing", hitAt = 0.357, len = 1.0, reach = 20.3, width = 15.9, shape = "lane" },
	["136281912863528"] = { name = "Whip Blade: Rising Vertical Slash", cat = "breathing", hitAt = 0.240, len = 1.0, reach = 18.8, width = 14.7, shape = "lane" },
	["100990285405088"] = { name = "Whip Blade: Shifting Thrust", cat = "breathing", hitAt = 0.300, len = 1.0, reach = 21.3, width = 14.7, shape = "lane" },
	["95400068788207"] = { name = "Whip Blade: Surface Slash", cat = "breathing", hitAt = 0.542, len = 1.216, reach = 26.0, width = 18.4, shape = "lane" },
	["134020577619971"] = { name = "Whip Blade: Thrust", cat = "breathing", hitAt = 0.329, len = 1.0, reach = 20.3, width = 15.9, shape = "lane" },
	["131224529193765"] = { name = "Whip Blade: Thrust", cat = "breathing", hitAt = 0.329, len = 1.0, reach = 20.3, width = 15.9, shape = "lane" },
	["82067081765871"] = { name = "Whip Blade: Wheelcut", cat = "breathing", hitAt = 0.187, len = 1.666, reach = 26.0, width = 18.4, shape = "lane", multiHits = { 0.187, 0.297, 0.407, 0.517 } },
	["97482492158334"] = { name = "Whip Blade: Whirling Rising Slash", cat = "breathing", hitAt = 0.315, len = 0.85, reach = 26.0, width = 18.4, shape = "lane" },
	["78755473676699"] = { name = "NPC CrawlerDemon ChargeRoar", cat = "npc", hitAt = 1.075, len = 2.0, reach = 18.0, width = 18.0, shape = "circle" },
	["75988784806489"] = { name = "NPC CrawlerDemon Swing 1", cat = "npc", hitAt = 0.458, len = 0.833, reach = 12.5, width = 8.0, shape = "lane" },
	["123793554722807"] = { name = "NPC CrawlerDemon Swing 2", cat = "npc", hitAt = 0.375, len = 0.833, reach = 12.5, width = 8.0, shape = "lane" },
	["131324907921733"] = { name = "NPC CrawlerDemon SwingHeavy", cat = "npc", hitAt = 0.35, len = 1.0, reach = 16.0, width = 12.0, shape = "lane", guardbreak = true, blockable = false, resp = "dodge" },
	["106489322754283"] = { name = "NPC FishDemon ChargeRoar", cat = "npc", hitAt = 0.791, len = 1.416, reach = 20.5, width = 19.5, shape = "circle" },
	["100406776445551"] = { name = "NPC FishDemon SLAM ANIM", cat = "npc", hitAt = 2.391, len = 3.5, reach = 17.5, width = 12.5, shape = "circle", groundOnly = true },
	["89840346428051"] = { name = "NPC FishDemon Swing 1", cat = "npc", hitAt = 0.55, len = 1.0, reach = 15.0, width = 9.5, shape = "lane" },
	["112155766524595"] = { name = "NPC FishDemon Swing 2", cat = "npc", hitAt = 0.381, len = 1.0, reach = 15.0, width = 9.5, shape = "lane" },
	["95893358311161"] = { name = "NPC FishDemon SwingHeavy", cat = "npc", hitAt = 0.791, len = 1.416, reach = 17.5, width = 12.5, shape = "lane", guardbreak = true, blockable = false, resp = "dodge" },
	-- Measured on PV1066: damage ticks from track position 0.65 to 1.73. The server ends any guard after ~0.9 s,
	-- so one block cannot cover it: dash out on the first tick and block what still reaches us.
	["12479234506"] = { name = "NPC Hand_Demon ChargeRoar", cat = "npc", hitAt = 0.69, multiHits = { 0.69, 0.95, 1.2, 1.45, 1.7 }, len = 2.0, reach = 20.5, width = 19.5, shape = "circle", resp = "dodge" },
	["82165133143657"] = { name = "NPC HeadlessDemon ChargeRoar", cat = "npc", hitAt = 0.958, len = 2.0, reach = 18.0, width = 18.0, shape = "circle" },
	["130642179790781"] = { name = "NPC HeadlessDemon Swing 1", cat = "npc", hitAt = 0.275, len = 0.5, reach = 12.5, width = 8.0, shape = "lane" },
	["104624076057366"] = { name = "NPC HeadlessDemon Swing 2", cat = "npc", hitAt = 0.291, len = 0.5, reach = 12.5, width = 8.0, shape = "lane" },
	["139456444965718"] = { name = "NPC HeadlessDemon SwingHeavy", cat = "npc", hitAt = 0.325, len = 1.0, reach = 16.0, width = 12.0, shape = "lane", guardbreak = true, blockable = false, resp = "dodge" },
	["95237831104838"] = { name = "NPC LargeDemon ChargeRoar", cat = "npc", hitAt = 3.041, len = 5.9, reach = 20.5, width = 19.5, shape = "circle" },
	["108020193616924"] = { name = "NPC LargeDemon Swing 1", cat = "npc", hitAt = 0.458, len = 0.666, reach = 15.0, width = 9.5, shape = "lane" },
	["131927728467967"] = { name = "NPC LargeDemon Swing 2", cat = "npc", hitAt = 0.408, len = 0.8, reach = 15.0, width = 9.5, shape = "lane" },
	["135368705043784"] = { name = "NPC LargeDemon SwingHeavy", cat = "npc", hitAt = 0.975, len = 1.833, reach = 18.0, width = 12.5, shape = "lane", guardbreak = true, blockable = false, resp = "dodge" },
	["128553590268465"] = { name = "NPC MantisDemon ChargeRoar", cat = "npc", hitAt = 0.958, len = 2.0, reach = 18.0, width = 18.0, shape = "circle" },
	["98302460831762"] = { name = "NPC MantisDemon Swing 1", cat = "npc", hitAt = 0.375, len = 0.833, reach = 12.5, width = 8.0, shape = "lane" },
	["96868996638479"] = { name = "NPC MantisDemon Swing 2", cat = "npc", hitAt = 0.291, len = 0.833, reach = 12.5, width = 8.0, shape = "lane" },
	["78566332076418"] = { name = "NPC MantisDemon SwingHeavy", cat = "npc", hitAt = 0.375, len = 1.0, reach = 16.0, width = 12.0, shape = "lane", guardbreak = true, blockable = false, resp = "dodge" },
	["17248083631"] = { name = "NPC MuscleDemon ChargeRoar", cat = "npc", hitAt = 1.191, len = 2.849, reach = 20.5, width = 19.5, shape = "circle" },
	["17172838294"] = { name = "NPC MuscleDemon Swing 1", cat = "npc", hitAt = 0.481, len = 1.183, reach = 15.0, width = 9.5, shape = "lane" },
	["17172841381"] = { name = "NPC MuscleDemon Swing 2", cat = "npc", hitAt = 0.498, len = 1.299, reach = 15.0, width = 9.5, shape = "lane" },
	["17167876049"] = { name = "NPC MuscleDemon SwingHeavy", cat = "npc", hitAt = 0.683, len = 1.316, reach = 18.0, width = 12.5, shape = "lane", guardbreak = true, blockable = false, resp = "dodge" },
	["92750400594973"] = { name = "NPC SpiderDemon ChargeRoar", cat = "npc", hitAt = 0.958, len = 2.0, reach = 18.0, width = 18.0, shape = "circle" },
	["91704076119884"] = { name = "NPC SpiderDemon SpitAttack", cat = "npc", hitAt = 0.55, len = 1.0, reach = 28.0, width = 8.0, shape = "ray" },
	["97765623615161"] = { name = "NPC SpiderDemon Swing 1", cat = "npc", hitAt = 0.358, len = 0.883, reach = 12.5, width = 8.0, shape = "lane" },
	["118839283516161"] = { name = "NPC SpiderDemon Swing 2", cat = "npc", hitAt = 0.375, len = 0.866, reach = 12.5, width = 8.0, shape = "lane" },
	["128588988263790"] = { name = "NPC SpiderDemon SwingHeavy", cat = "npc", hitAt = 0.325, len = 1.183, reach = 16.0, width = 12.0, shape = "lane", guardbreak = true, blockable = false, resp = "dodge" },
	["125676322028908"] = { name = "NPC TallDemon ChargeRoar", cat = "npc", hitAt = 1.075, len = 2.0, reach = 20.5, width = 19.5, shape = "circle" },
	["137486230728939"] = { name = "NPC TallDemon Swing 1", cat = "npc", hitAt = 0.317, len = 0.833, reach = 15.0, width = 9.5, shape = "lane" },
	["95851786218933"] = { name = "NPC TallDemon Swing 2", cat = "npc", hitAt = 0.317, len = 0.833, reach = 15.0, width = 9.5, shape = "lane" },
	["113917586308171"] = { name = "NPC TallDemon SwingHeavy", cat = "npc", hitAt = 0.399, len = 1.0, reach = 18.0, width = 12.5, shape = "lane", guardbreak = true, blockable = false, resp = "dodge" },
	["100921399227121"] = { name = "NPC TongueDemon ChargeRoar", cat = "npc", hitAt = 1.083, len = 2.0, reach = 18.0, width = 18.0, shape = "circle" },
	["127692314562393"] = { name = "NPC TongueDemon Swing 1", cat = "npc", hitAt = 0.391, len = 0.833, reach = 12.5, width = 8.0, shape = "lane" },
	["72892713377575"] = { name = "NPC TongueDemon Swing 2", cat = "npc", hitAt = 0.133, len = 0.833, reach = 12.5, width = 8.0, shape = "lane" },
	["77211261155160"] = { name = "NPC TongueDemon SwingHeavy", cat = "npc", hitAt = 0.375, len = 1.0, reach = 16.0, width = 12.0, shape = "lane", guardbreak = true, blockable = false, resp = "dodge" },
	["12378289241"] = { name = "NPC 1 Swing 1", cat = "npc", hitAt = 0.365, len = 0.833, reach = 14.5, width = 11.0, shape = "lane", release = NPC_RELEASE },
	["12378293285"] = { name = "NPC 1 Swing 2", cat = "npc", hitAt = 0.365, len = 0.833, reach = 14.5, width = 11.0, shape = "lane", release = NPC_RELEASE },
	["12471770267"] = { name = "NPC 1 SwingHeavy", cat = "npc", hitAt = 0.380, len = 1.0, reach = 16.0, width = 12.0, shape = "lane", guardbreak = true, blockable = false, resp = "dodge" },
	["12934301557"] = { name = "NPC 2 Swing 1", cat = "npc", hitAt = 0.365, len = 0.833, reach = 14.5, width = 11.0, shape = "lane", release = NPC_RELEASE },
	["12934303610"] = { name = "NPC 2 Swing 2", cat = "npc", hitAt = 0.365, len = 0.833, reach = 14.5, width = 11.0, shape = "lane", release = NPC_RELEASE },
	-- Measured on Fat Savage Demon, PV1066: damage at track position 0.378 and 0.401 (was a 0.474 kinematic guess).
	["12934568935"] = { name = "NPC 2 SwingHeavy", cat = "npc", hitAt = 0.385, len = 1.0, reach = 16.0, width = 12.0, shape = "lane", guardbreak = true, blockable = false, resp = "dodge" },
	["114963944500430"] = { name = "Akaza Swing 1", cat = "weapon", hitAt = 0.275, len = 0.5, reach = 11.5, width = 7.0, shape = "lane", weaponScale = true },
	["140516316607535"] = { name = "Akaza Swing 2", cat = "weapon", hitAt = 0.275, len = 0.5, reach = 11.5, width = 7.0, shape = "lane", weaponScale = true },
	["110422029540939"] = { name = "Akaza Swing 3", cat = "weapon", hitAt = 0.316, len = 0.833, reach = 11.5, width = 7.0, shape = "lane", weaponScale = true },
	["117495825093770"] = { name = "Arrow Swing 1", cat = "weapon", hitAt = 0.391, len = 0.616, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["84167779514722"] = { name = "Arrow Swing 2", cat = "weapon", hitAt = 0.375, len = 0.883, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["116193058630291"] = { name = "Arrow Swing 3", cat = "weapon", hitAt = 0.247, len = 0.649, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["105005281614769"] = { name = "Arrow Swing 4", cat = "weapon", hitAt = 0.375, len = 0.683, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["133075846041696"] = { name = "Axe and Flail Old Swing 1", cat = "weapon", hitAt = 0.325, len = 1.25, reach = 15.0, width = 8.5, shape = "lane", weaponScale = true },
	["130063443100275"] = { name = "Axe and Flail Old Swing 2", cat = "weapon", hitAt = 0.35, len = 1.25, reach = 15.0, width = 8.5, shape = "lane", weaponScale = true },
	["86552312023244"] = { name = "Axe and Flail Old Swing 3", cat = "weapon", hitAt = 0.45, len = 1.116, reach = 15.0, width = 8.5, shape = "lane", weaponScale = true },
	["78644074055527"] = { name = "Axe and Flail Swing 1", cat = "weapon", hitAt = 0.542, len = 1.25, reach = 15.5, width = 9.0, shape = "lane", weaponScale = true },
	["94063332863303"] = { name = "Axe and Flail Swing 2", cat = "weapon", hitAt = 0.542, len = 1.25, reach = 15.5, width = 9.0, shape = "lane", weaponScale = true },
	["74150618189972"] = { name = "Axe and Flail Swing 3", cat = "weapon", hitAt = 0.583, len = 1.25, reach = 15.5, width = 9.0, shape = "lane", weaponScale = true },
	["90794013898855"] = { name = "Biwa Swing 1", cat = "weapon", hitAt = 0.275, len = 0.566, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["94955230561615"] = { name = "Biwa Swing 2", cat = "weapon", hitAt = 0.316, len = 0.5, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["78970968124809"] = { name = "Biwa Swing 3", cat = "weapon", hitAt = 0.316, len = 0.55, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["136002081462705"] = { name = "BloodScythe Swing 1", cat = "weapon", hitAt = 0.325, len = 0.833, reach = 12.0, width = 7.5, shape = "lane", weaponScale = true },
	["118748761326059"] = { name = "BloodScythe Swing 2", cat = "weapon", hitAt = 0.325, len = 0.833, reach = 12.0, width = 7.5, shape = "lane", weaponScale = true },
	["82751510798029"] = { name = "BloodScythe Swing 3", cat = "weapon", hitAt = 0.275, len = 0.833, reach = 12.0, width = 7.5, shape = "lane", weaponScale = true },
	["122957609064426"] = { name = "Demon Flames Swing 1", cat = "weapon", hitAt = 0.358, len = 0.583, reach = 10.5, width = 7.0, shape = "lane", weaponScale = true },
	["70730933037601"] = { name = "Demon Flames Swing 2", cat = "weapon", hitAt = 0.358, len = 0.583, reach = 10.5, width = 7.0, shape = "lane", weaponScale = true },
	["129977521732344"] = { name = "Demon Flames Swing 3", cat = "weapon", hitAt = 0.358, len = 0.583, reach = 10.5, width = 7.0, shape = "lane", weaponScale = true },
	["93509317884368"] = { name = "Demon Flames Swing 4", cat = "weapon", hitAt = 0.358, len = 0.583, reach = 10.5, width = 7.0, shape = "lane", weaponScale = true },
	["131018898540176"] = { name = "Douma Swing 1", cat = "weapon", hitAt = 0.325, len = 0.833, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["87050600796543"] = { name = "Douma Swing 2", cat = "weapon", hitAt = 0.325, len = 0.833, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["133467971807935"] = { name = "Douma Swing 3", cat = "weapon", hitAt = 0.375, len = 0.949, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["106512854050219"] = { name = "Dual Chained Cleavers Swing 1", cat = "weapon", hitAt = 0.325, len = 0.833, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["98407683592963"] = { name = "Dual Chained Cleavers Swing 2", cat = "weapon", hitAt = 0.308, len = 0.833, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["107780513052787"] = { name = "Dual Chained Cleavers Swing 3", cat = "weapon", hitAt = 0.267, len = 0.699, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["128960804765215"] = { name = "Dual Katanas Swing 1", cat = "weapon", hitAt = 0.235, len = 0.833, reach = 10.5, width = 7.0, shape = "lane", weaponScale = true },
	["79852390175718"] = { name = "Dual Katanas Swing 2", cat = "weapon", hitAt = 0.235, len = 0.833, reach = 10.5, width = 7.0, shape = "lane", weaponScale = true },
	["139523947244480"] = { name = "Dual Katanas Swing 3", cat = "weapon", hitAt = 0.230, len = 0.833, reach = 10.5, width = 7.0, shape = "lane", weaponScale = true },
	["104501855908218"] = { name = "Enmu Swing 1", cat = "weapon", hitAt = 0.216, len = 0.833, reach = 12.5, width = 7.5, shape = "lane", weaponScale = true },
	["108085668986090"] = { name = "Enmu Swing 2", cat = "weapon", hitAt = 0.308, len = 0.833, reach = 12.5, width = 7.5, shape = "lane", weaponScale = true },
	["109389209093322"] = { name = "Enmu Swing 3", cat = "weapon", hitAt = 0.308, len = 0.833, reach = 12.5, width = 7.5, shape = "lane", weaponScale = true },
	["87278558209945"] = { name = "Enmu TentacleSwing 1", cat = "weapon", hitAt = 0.275, len = 0.666, reach = 12.5, width = 7.5, shape = "lane", weaponScale = true },
	["114747878732868"] = { name = "Enmu TentacleSwing 2", cat = "weapon", hitAt = 0.35, len = 0.833, reach = 12.5, width = 7.5, shape = "lane", weaponScale = true },
	["117323285054877"] = { name = "Enmu TentacleSwing 3", cat = "weapon", hitAt = 0.35, len = 0.833, reach = 12.5, width = 7.5, shape = "lane", weaponScale = true },
	["136896697359366"] = { name = "Fist Swing 1", cat = "weapon", hitAt = 0.275, len = 0.8, reach = 10.0, width = 6.5, shape = "lane", weaponScale = true },
	["85951209744804"] = { name = "Fist Swing 2", cat = "weapon", hitAt = 0.275, len = 0.5, reach = 10.0, width = 6.5, shape = "lane", weaponScale = true },
	["71699905210172"] = { name = "Fist Swing 3", cat = "weapon", hitAt = 0.291, len = 0.5, reach = 10.0, width = 6.5, shape = "lane", weaponScale = true },
	["85095741237424"] = { name = "Fist Swing 4", cat = "weapon", hitAt = 0.291, len = 0.5, reach = 10.0, width = 6.5, shape = "lane", weaponScale = true },
	["72073358962771"] = { name = "Gyokko Swing 1", cat = "weapon", hitAt = 0.275, len = 0.583, reach = 10.5, width = 7.0, shape = "lane", weaponScale = true },
	["81015250378796"] = { name = "Gyokko Swing 2", cat = "weapon", hitAt = 0.275, len = 0.583, reach = 10.5, width = 7.0, shape = "lane", weaponScale = true },
	["96218306799741"] = { name = "Gyokko Swing 3", cat = "weapon", hitAt = 0.308, len = 0.583, reach = 10.5, width = 7.0, shape = "lane", weaponScale = true },
	["85491555652322"] = { name = "Hairo Swing 1", cat = "weapon", hitAt = 0.275, len = 0.583, reach = 10.5, width = 7.0, shape = "lane", weaponScale = true },
	["74930723516307"] = { name = "Hairo Swing 2", cat = "weapon", hitAt = 0.316, len = 0.5, reach = 10.5, width = 7.0, shape = "lane", weaponScale = true },
	["133178078574015"] = { name = "Hairo Swing 3", cat = "weapon", hitAt = 0.275, len = 0.583, reach = 10.5, width = 7.0, shape = "lane", weaponScale = true },
	["134929736595308"] = { name = "HairoForm Swing 1", cat = "weapon", hitAt = 0.308, len = 0.616, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["81779390960559"] = { name = "HairoForm Swing 2", cat = "weapon", hitAt = 0.291, len = 0.649, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["134854562885949"] = { name = "HairoForm Swing 3", cat = "weapon", hitAt = 0.366, len = 0.616, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["14876474667"] = { name = "HandDemon Swing 1", cat = "weapon", hitAt = 1.042, len = 1.566, reach = 14.0, width = 8.5, shape = "lane", weaponScale = true },
	["14876478177"] = { name = "HandDemon SwingHeavy", cat = "weapon", hitAt = 0.658, len = 1.566, reach = 15.5, width = 9.5, shape = "lane", weaponScale = true },
	["129491950553351"] = { name = "Hantengu Swing 1", cat = "weapon", hitAt = 0.291, len = 0.833, reach = 12.5, width = 7.5, shape = "lane", weaponScale = true },
	["104266093870045"] = { name = "Hantengu Swing 2", cat = "weapon", hitAt = 0.291, len = 0.833, reach = 12.5, width = 7.5, shape = "lane", weaponScale = true },
	["73932785329033"] = { name = "Hantengu Swing 3", cat = "weapon", hitAt = 0.275, len = 0.833, reach = 12.5, width = 7.5, shape = "lane", weaponScale = true },
	["115303424547856"] = { name = "Hiasobi Temari Swing 1", cat = "weapon", hitAt = 0.325, len = 0.6, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["125418011270929"] = { name = "Hiasobi Temari Swing 2", cat = "weapon", hitAt = 0.341, len = 0.683, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["120259486116215"] = { name = "Hiasobi Temari Swing 3", cat = "weapon", hitAt = 0.341, len = 0.649, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["94317075057628"] = { name = "Hiasobi Temari Swing 4", cat = "weapon", hitAt = 0.625, len = 0.966, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["130259369625634"] = { name = "Hiasobi Temari Swing 5", cat = "weapon", hitAt = 0.525, len = 1.083, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["96747725033769"] = { name = "Katana Swing 1", cat = "weapon", hitAt = 0.237, len = 0.816, reach = 10.5, width = 6.8, shape = "lane", weaponScale = true },
	["126497145789890"] = { name = "Katana Swing 2", cat = "weapon", hitAt = 0.233, len = 0.733, reach = 10.5, width = 6.8, shape = "lane", weaponScale = true },
	["82783009023595"] = { name = "Katana Swing 3", cat = "weapon", hitAt = 0.247, len = 0.816, reach = 10.5, width = 6.8, shape = "lane", weaponScale = true },
	["86345034464310"] = { name = "KokushiboFF Swing 1", cat = "weapon", hitAt = 0.424, len = 0.716, reach = 14.5, width = 8.5, shape = "lane", weaponScale = true },
	["94987219493777"] = { name = "KokushiboFF Swing 2", cat = "weapon", hitAt = 0.258, len = 0.55, reach = 14.5, width = 8.5, shape = "lane", weaponScale = true },
	["77119445485125"] = { name = "KokushiboFF Swing 3", cat = "weapon", hitAt = 0.341, len = 0.699, reach = 14.5, width = 8.5, shape = "lane", weaponScale = true },
	["130144241017237"] = { name = "Lightning Swing 1", cat = "weapon", hitAt = 0.316, len = 0.733, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["133137627707113"] = { name = "Lightning Swing 2", cat = "weapon", hitAt = 0.275, len = 0.583, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["78327356937686"] = { name = "Lightning Swing 3", cat = "weapon", hitAt = 0.266, len = 0.866, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["85322541676882"] = { name = "Monster Swing 1", cat = "weapon", hitAt = 0.391, len = 0.833, reach = 13.0, width = 8.0, shape = "lane", weaponScale = true },
	["73645759634005"] = { name = "Monster Swing 2", cat = "weapon", hitAt = 0.391, len = 0.833, reach = 13.0, width = 8.0, shape = "lane", weaponScale = true },
	["80171917152178"] = { name = "Muzan BDA Swing 1", cat = "weapon", hitAt = 0.358, len = 0.616, reach = 12.5, width = 7.5, shape = "lane", weaponScale = true },
	["85878027087029"] = { name = "Muzan BDA Swing 2", cat = "weapon", hitAt = 0.375, len = 0.649, reach = 12.5, width = 7.5, shape = "lane", weaponScale = true },
	["85882075992564"] = { name = "Muzan BDA Swing 3", cat = "weapon", hitAt = 0.525, len = 1.299, reach = 12.5, width = 7.5, shape = "lane", weaponScale = true },
	["94965198201580"] = { name = "MuzanFF Swing 1", cat = "weapon", hitAt = 0.411, len = 0.833, reach = 14.0, width = 8.5, shape = "lane", weaponScale = true },
	["116085977835739"] = { name = "MuzanFF Swing 2", cat = "weapon", hitAt = 0.45, len = 0.666, reach = 14.0, width = 8.5, shape = "lane", weaponScale = true },
	["125459345265734"] = { name = "MuzanFF Swing 3", cat = "weapon", hitAt = 0.266, len = 0.666, reach = 14.0, width = 8.5, shape = "lane", weaponScale = true },
	["83483440924341"] = { name = "Naginata Swing 1", cat = "weapon", hitAt = 0.325, len = 0.666, reach = 12.5, width = 7.0, shape = "lane", weaponScale = true },
	["87449532757549"] = { name = "Naginata Swing 2", cat = "weapon", hitAt = 0.342, len = 0.666, reach = 12.5, width = 7.0, shape = "lane", weaponScale = true },
	["72560267200339"] = { name = "Naginata Swing 3", cat = "weapon", hitAt = 0.325, len = 0.666, reach = 12.5, width = 7.0, shape = "lane", weaponScale = true },
	["103392604743092"] = { name = "Obi Swing 1", cat = "weapon", hitAt = 0.275, len = 0.75, reach = 13.5, width = 7.5, shape = "lane", weaponScale = true },
	["132226941300083"] = { name = "Obi Swing 2", cat = "weapon", hitAt = 0.258, len = 0.75, reach = 13.5, width = 7.5, shape = "lane", weaponScale = true },
	["101906411866165"] = { name = "Obi Swing 3", cat = "weapon", hitAt = 0.266, len = 0.75, reach = 13.5, width = 7.5, shape = "lane", weaponScale = true },
	["90341621448829"] = { name = "RockSpike Swing 1", cat = "weapon", hitAt = 0.308, len = 0.833, reach = 12.0, width = 7.5, shape = "lane", weaponScale = true },
	["99724603421632"] = { name = "RockSpike Swing 2", cat = "weapon", hitAt = 0.308, len = 0.833, reach = 12.0, width = 7.5, shape = "lane", weaponScale = true },
	["98383348511613"] = { name = "RockSpike Swing 3", cat = "weapon", hitAt = 0.275, len = 0.75, reach = 12.0, width = 7.5, shape = "lane", weaponScale = true },
	["136415704944403"] = { name = "Sonic Swing 1", cat = "weapon", hitAt = 0.258, len = 0.833, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["114120072757764"] = { name = "Sonic Swing 2", cat = "weapon", hitAt = 0.258, len = 0.833, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["96987598064367"] = { name = "Sonic Swing 3", cat = "weapon", hitAt = 0.233, len = 0.833, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["114088259546637"] = { name = "Speed Augmentation Swing 1", cat = "weapon", hitAt = 0.291, len = 0.616, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["106533517596001"] = { name = "Speed Augmentation Swing 2", cat = "weapon", hitAt = 0.325, len = 0.649, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["128265585313187"] = { name = "Speed Augmentation Swing 3", cat = "weapon", hitAt = 0.325, len = 0.649, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["129454469366608"] = { name = "Speed Augmentation Swing 4", cat = "weapon", hitAt = 0.341, len = 0.649, reach = 11.0, width = 7.0, shape = "lane", weaponScale = true },
	["140421139545548"] = { name = "Spider BDA Form Swing 1", cat = "weapon", hitAt = 0.341, len = 0.666, reach = 12.5, width = 8.0, shape = "lane", weaponScale = true },
	["133729797375435"] = { name = "Spider BDA Form Swing 2", cat = "weapon", hitAt = 0.341, len = 0.666, reach = 12.5, width = 8.0, shape = "lane", weaponScale = true },
	["97158533614354"] = { name = "Spider BDA Form Swing 3", cat = "weapon", hitAt = 0.441, len = 0.75, reach = 12.5, width = 8.0, shape = "lane", weaponScale = true },
	["135919343879354"] = { name = "Spider BDA Swing 3", cat = "weapon", hitAt = 0.391, len = 0.666, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["97906627974769"] = { name = "Spider Swing 1", cat = "weapon", hitAt = 0.275, len = 0.583, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["123630253663381"] = { name = "Spider Swing 2", cat = "weapon", hitAt = 0.316, len = 0.5, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["97338764506248"] = { name = "Spider Swing 3", cat = "weapon", hitAt = 0.275, len = 0.583, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["108231766039469"] = { name = "SpiderForm Swing 1", cat = "weapon", hitAt = 0.275, len = 0.583, reach = 12.0, width = 7.5, shape = "lane", weaponScale = true },
	["89304135158663"] = { name = "SpiderForm Swing 2", cat = "weapon", hitAt = 0.299, len = 0.583, reach = 12.0, width = 7.5, shape = "lane", weaponScale = true },
	["136126736341263"] = { name = "SpiderForm Swing 3", cat = "weapon", hitAt = 0.333, len = 0.583, reach = 12.0, width = 7.5, shape = "lane", weaponScale = true },
	["138456227461905"] = { name = "Spike Swing 1", cat = "weapon", hitAt = 0.399, len = 0.833, reach = 12.5, width = 8.0, shape = "lane", weaponScale = true },
	["107784518416060"] = { name = "Spike Swing 2", cat = "weapon", hitAt = 0.399, len = 0.833, reach = 12.5, width = 8.0, shape = "lane", weaponScale = true },
	["133158254031903"] = { name = "Spike Swing 3", cat = "weapon", hitAt = 0.4, len = 0.833, reach = 12.5, width = 8.0, shape = "lane", weaponScale = true },
	["101090686670599"] = { name = "Staff Swing 1", cat = "weapon", hitAt = 0.325, len = 0.833, reach = 12.5, width = 7.0, shape = "lane", weaponScale = true },
	["80457823911514"] = { name = "Staff Swing 2", cat = "weapon", hitAt = 0.267, len = 0.833, reach = 12.5, width = 7.0, shape = "lane", weaponScale = true },
	["95017028127543"] = { name = "Staff Swing 3", cat = "weapon", hitAt = 0.258, len = 0.816, reach = 12.5, width = 7.0, shape = "lane", weaponScale = true },
	["122249028818150"] = { name = "Stinger Katana Swing 1", cat = "weapon", hitAt = 0.275, len = 0.666, reach = 10.5, width = 6.5, shape = "lane", weaponScale = true },
	["82107891348605"] = { name = "Stinger Katana Swing 2", cat = "weapon", hitAt = 0.275, len = 0.833, reach = 10.5, width = 6.5, shape = "lane", weaponScale = true },
	["138743272746288"] = { name = "String Swing 1", cat = "weapon", hitAt = 0.275, len = 0.716, reach = 13.0, width = 7.5, shape = "lane", weaponScale = true },
	["96544456803887"] = { name = "String Swing 2", cat = "weapon", hitAt = 0.275, len = 0.716, reach = 13.0, width = 7.5, shape = "lane", weaponScale = true },
	["108722662056522"] = { name = "String Swing 3", cat = "weapon", hitAt = 0.266, len = 0.683, reach = 13.0, width = 7.5, shape = "lane", weaponScale = true },
	["137406664074568"] = { name = "TanjiroFF Swing 1", cat = "weapon", hitAt = 0.691, len = 1.183, reach = 13.0, width = 8.0, shape = "lane", weaponScale = true },
	["114842685571450"] = { name = "TanjiroFF Swing 2", cat = "weapon", hitAt = 0.758, len = 1.333, reach = 13.0, width = 8.0, shape = "lane", weaponScale = true },
	["108626880147016"] = { name = "TanjiroFF Swing 3", cat = "weapon", hitAt = 0.708, len = 1.649, reach = 13.0, width = 8.0, shape = "lane", weaponScale = true },
	["105168905236797"] = { name = "Tanto and Shotgun Swing 1", cat = "weapon", hitAt = 0.275, len = 0.55, reach = 9.5, width = 6.5, shape = "lane", weaponScale = true },
	["99833867695710"] = { name = "Tanto and Shotgun Swing 2", cat = "weapon", hitAt = 0.25, len = 0.583, reach = 9.5, width = 6.5, shape = "lane", weaponScale = true },
	["115088385557886"] = { name = "Tanto and Shotgun Swing 3", cat = "weapon", hitAt = 0.292, len = 0.6, reach = 9.5, width = 6.5, shape = "lane", weaponScale = true },
	["121872951497335"] = { name = "Swamp Swing 1", cat = "weapon", hitAt = 0.275, len = 0.8, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["138571528471265"] = { name = "Swamp Swing 2", cat = "weapon", hitAt = 0.242, len = 0.766, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["82021176268032"] = { name = "Swamp Swing 3", cat = "weapon", hitAt = 0.292, len = 0.766, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["77205070699470"] = { name = "Tanto Swing 1", cat = "weapon", hitAt = 0.292, len = 0.666, reach = 9.0, width = 6.0, shape = "lane", weaponScale = true },
	["128367306934142"] = { name = "Tanto Swing 2", cat = "weapon", hitAt = 0.308, len = 0.666, reach = 9.0, width = 6.0, shape = "lane", weaponScale = true },
	["131686287650090"] = { name = "Tanto Swing 3", cat = "weapon", hitAt = 0.342, len = 0.666, reach = 9.0, width = 6.0, shape = "lane", weaponScale = true },
	["80331022433919"] = { name = "Whip Blade Swing 1", cat = "weapon", hitAt = 0.342, len = 0.866, reach = 16.5, width = 9.0, shape = "lane", weaponScale = true },
	["115514970039743"] = { name = "Whip Blade Swing 2", cat = "weapon", hitAt = 0.367, len = 0.833, reach = 16.5, width = 9.0, shape = "lane", weaponScale = true },
	["110942134194602"] = { name = "WindFan Swing 1", cat = "weapon", hitAt = 0.275, len = 0.833, reach = 12.0, width = 8.0, shape = "lane", weaponScale = true },
	["131714791842980"] = { name = "WindFan Swing 2", cat = "weapon", hitAt = 0.275, len = 0.833, reach = 12.0, width = 8.0, shape = "lane", weaponScale = true },
	["73069323228951"] = { name = "WindFan Swing 3", cat = "weapon", hitAt = 0.299, len = 0.833, reach = 12.0, width = 8.0, shape = "lane", weaponScale = true },
	["108653091880837"] = { name = "YoriichiDoll Swing 1", cat = "weapon", hitAt = 0.291, len = 0.833, reach = 12.5, width = 7.5, shape = "lane", weaponScale = true },
	["133165252633922"] = { name = "YoriichiDoll Swing 2", cat = "weapon", hitAt = 0.291, len = 0.833, reach = 12.5, width = 7.5, shape = "lane", weaponScale = true },
	["130268732137655"] = { name = "YoriichiDoll Swing 3", cat = "weapon", hitAt = 0.291, len = 0.833, reach = 12.5, width = 7.5, shape = "lane", weaponScale = true },
	["94743470142079"] = { name = "Zohakuten Swing 1", cat = "weapon", hitAt = 0.316, len = 0.666, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["116348744452098"] = { name = "Zohakuten Swing 2", cat = "weapon", hitAt = 0.316, len = 0.666, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
	["103483862078181"] = { name = "Zohakuten Swing 3", cat = "weapon", hitAt = 0.275, len = 0.666, reach = 11.5, width = 7.5, shape = "lane", weaponScale = true },
}

-- Effects and projectiles sent to the client (LocalEffectModules/*.luau)
Catalogs.PACKETS = {
	-- Live server BasePart projectiles (tracked via RenderStepped velocity + 3D CPA)
	["Play-Ball-Projectile"]      = { kind = "part_proj", field = "Projectile", radius = 5.5, resp = "parry", cat = "projectiles", label = "Temari Play Ball" },
	["Sixfold-Temari-Projectile"] = { kind = "part_proj", field = "Projectile", radius = 6.0, resp = "parry", cat = "projectiles", label = "Sixfold Temari" },
	["Log-Throw-Projectile"]      = { kind = "part_proj", field = "Projectile", radius = 6.5, resp = "parry", cat = "projectiles", label = "Breathless Log Throw" },
	["Claw-Slash-Upgrade1"]       = { kind = "part_proj", field = "Projectile", state = "Projectile", radius = 6.0, resp = "parry", cat = "projectiles", label = "Flying Claw Slash" },
	["Flame-Blast"]               = { kind = "part_proj", field = "CosmeticBullet", state = "Shoot", cancelState = "Cancel", radius = 7.0, resp = "parry", cat = "projectiles", label = "Demon Flame Blast" },
	["Kokushibo-Move"]            = { kind = "part_proj", field = "CosmeticBullet", state = "Shoot", radius = 8.0, resp = "parry", cat = "projectiles", label = "Kokushibo Moon Slash" },
	-- Tweened Origin->End projectiles with exact travel duration
	["ArrowBlast"]                = { kind = "tween_proj", stateField = "SkillType", fireState = "Blast", cancelState = "Cancel", idField = "ID", duration = 0.35, radius = 6.5, resp = "parry", cat = "projectiles", label = "Arrow Blast" },
	["ArrowM1Blast"]              = { kind = "tween_proj", intervalField = "Interval", steps = 10, idField = "ID", radius = 5.5, resp = "parry", cat = "projectiles", label = "Arrow M1 Blast" },
	["enmuBallThrow"]             = { kind = "tween_proj", startField = "startCF", endField = "targetPos", durField = "travel", defaultDur = 0.70, cancelField = "action", cancelVal = "detonate", idField = "id", radius = 7.5, resp = "parry", cat = "projectiles", label = "Enmu Ball Throw" },
	-- Ground and area hazards with their server delay
	["HeelCrush"]                 = { kind = "heel_rings", radius = 8.5, groundOnly = true, resp = "dodge", unparryable = false, cat = "vfx", label = "Heel Crush Rings" },
	["iceShards"]                 = { kind = "timed_aoe", posField = "startPos", hitAt = 0.52, radius = 12.0, resp = "parry", cat = "vfx", label = "Douma Ice Shards" },
	["iceBuddha"]                 = { kind = "timed_aoe", cfField = "spawnCF", hitAt = 0.96, radius = 26.0, resp = "parry", cat = "vfx", label = "Douma Ice Buddha" },
	["Flame-Call"]                = { kind = "timed_aoe", state = "Summon", cfField = "impactCFrame", durField = "impactDelay", hitAt = 1.80, radius = 20.0, resp = "dodge", guardbreak = true, cat = "vfx", label = "Flame Call Dragon" },
	["Nagi-Guardbreak"]           = { kind = "timed_aoe", cfField = "impactCFrame", hitAt = 0.16, radius = 20.0, resp = "dodge", unparryable = true, cat = "vfx", label = "Nagi Burst" },
	["Full-AOE-Spin"]             = { kind = "char_aoe", hitAt = 0.28, radius = 18.0, resp = "parry", cat = "vfx", label = "NPC Full AOE Spin" },
	["Slam-Forward-Backward"]     = { kind = "char_aoe", hitAt = 0.30, radius = 18.0, groundOnly = true, resp = "parry", cat = "vfx", label = "NPC Slam Fwd/Back" },
	["rockSwipe"]                 = { kind = "timed_aoe", cfField = "spawnCF", hitAt = 0.20, radius = 14.0, groundOnly = true, resp = "parry", cat = "vfx", label = "Rock Swipe" },
	["rockSwipe2"]                = { kind = "timed_aoe", cfField = "spawnCF", hitAt = 0.22, radius = 16.0, groundOnly = true, resp = "parry", cat = "vfx", label = "Rock Swipe Wave" },
	["Swamp-Spin"]                = { kind = "char_aoe", state = "Start", cancelState = "End", hitAt = 0.24, radius = 18.0, resp = "parry", cat = "vfx", label = "Swamp Spin" },
	["Swamp-Undertow"]            = { kind = "char_aoe", state = "Whirlpool", cancelState = "WhirlpoolEnd", hitAt = 0.30, radius = 18.0, resp = "dodge", cat = "vfx", label = "Swamp Undertow" },
	["Wind-ball"]                 = { kind = "wind_ball", radius = 13.0, resp = "parry", cat = "projectiles", label = "Wind Ball" },
	-- Enmu's monster form (EnmuBoss.luau)
	["EnmuBoss"]                  = { kind = "enmu_boss", cat = "boss", label = "Enmu Monster Boss" },
	-- Counter VFX signals (reinforce COUNTER_STANCES when VFX arrives)
	["Hatred-Counter"]            = { kind = "counter_fx", state = "Enable", duration = 2.0 },
	["Muzan-Counter"]             = { kind = "counter_fx", state = "StartUp", duration = 1.6 },
	["Mist-Counter"]              = { kind = "counter_fx", state = "StartUp", duration = 1.6 },
	["Dead-Calm-V2"]              = { kind = "counter_fx", duration = 4.0 },
	-- Real Server Outcome Oracles
	["Parry-Effect"]              = { kind = "oracle_parry" },
	["Parry Effect"]              = { kind = "oracle_parry" },
	["dodgeSmear"]                = { kind = "oracle_dodge" },
	["SuperFeint"]                = { kind = "feint_cancel" },
}

-- R6 bodies play the animation in the "ID" attribute instead of AnimationId (MovementController/Run does the same
-- swap). Of 416 attacks with such a version 407 have the same length; these differ, so they carry their own timing.
local R6_TIMING = {
	["73185032034375"]  = { hitAt = 0.550, len = 1.667 }, -- Axe and Flail: Dashing Strike
	["77315305386818"]  = { hitAt = 0.275, len = 0.850 }, -- Axe and Flail: Left Ascending Slash
	["84038699694538"]  = { hitAt = 0.275, len = 0.850 }, -- Axe and Flail: Right Ascending Slash
	["96994499778218"]  = { hitAt = 0.358, len = 1.167 }, -- Axe and Flail: Blade Screen
	["73855358335028"]  = { hitAt = 0.792, len = 1.333 }, -- Axe and Flail: Charged Strike
	["140231244307304"] = { hitAt = 0.225, len = 1.000 }, -- Axe and Flail: Cleave
	["109273997400301"] = { hitAt = 0.675, len = 1.667 }, -- Axe and Flail: Leap Cut
	["108128627360541"] = { hitAt = 0.400, len = 1.000 }, -- Axe and Flail: Horizontal Cut
}

-- Gives every R6 version the entry of its main animation. Listed ids are never overwritten, an attack beats a
-- non-threat, and when two attacks share an id the earlier hit wins: a guard can be held longer, not sent back.
function Catalogs.linkR6(root)
	local attacks, others = {}, {}
	for _, anim in ipairs(root:GetDescendants()) do
		local alt = anim:IsA("Animation") and anim:GetAttribute("ID")
		local altId = type(alt) == "string" and alt:match("%d+")
		local mainId = altId and anim.AnimationId:match("%d+")
		local listed = altId and (Catalogs.ATTACKS[altId] or Catalogs.NON_THREATS[altId] or Catalogs.COUNTER_STANCES[altId])
		if mainId and mainId ~= altId and not listed then
			local spec = Catalogs.ATTACKS[mainId]
			if spec then
				if not attacks[altId] or spec.hitAt < attacks[altId].hitAt then attacks[altId] = spec end
			elseif Catalogs.COUNTER_STANCES[mainId] then
				others[altId] = "COUNTER_STANCES"
			elseif Catalogs.NON_THREATS[mainId] and not others[altId] then
				others[altId] = "NON_THREATS"
			end
		end
	end

	local linked = 0
	for altId, spec in pairs(attacks) do
		local own = R6_TIMING[altId]
		if own then
			spec = table.clone(spec)
			spec.hitAt, spec.len, spec.multiHits = own.hitAt, own.len, nil
		end
		Catalogs.ATTACKS[altId] = spec
		linked += 1
	end
	for altId, list in pairs(others) do
		if not attacks[altId] then
			Catalogs[list][altId] = (list == "NON_THREATS") or { name = "R6 counter", len = 1.5 }
		end
	end
	Catalogs.R6Linked = linked
	return linked
end
Catalogs.linkR6(ClientCtx.Services.ReplicatedStorage)

ClientCtx.Catalogs = Catalogs
