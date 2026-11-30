// Cyberslop AV Flight 1.0.0 - charter, pilot and Night Hunter state machine.
// Build 25 (2026-11-29, test report on build 24: "the AV still lands too aggresively sometimes and too close to the ground";
// "double tapping K makes the AV go all the way up before it goes back to V. it should be smarter and just go back to
// V from where it stands"). The fetch is a direct hop now (Autopilot.reds). The landing: on build 24 the fetch was
// again handed back in the air (1.47 m over the resting height, the hull read as standing still for 0.67 s while the
// flight DLL reported 1.47 m/s of sink), cause not known. TEMPORARY: a landing trace (TdTrace: 10 lines a second under
// 4 m, and 3 s after the hand-back) to see whether the hull really stops in the air or its position reads stale.
// Build 24 (2026-11-29, test report after the first logged run: "landing still puts it a bit too close to the ground, it's clipping
// with the ground"; "exiting doesn't open the door but rather teleports V out ... the door stays open for a few seconds
// before closing when that happens and door should always open before exiting"). Log 14:31-14:32: V's own three landings
// and the fetch were handed back to game physics 1.40 / 2.26 / 2.45 / 0.56 m over the resting height (the contact test
// fired in the air), so the hull fell the rest; the charter's own arrival was handed back at 0.04 m. The contact test
// now needs the hull to stand still (2 cm, up or down) for 0.3 s close to its resting height and 0.6 s higher up, and
// no hand-back while it still rises. The door opens when V starts getting out (the exit state's start, Hooks.reds; the
// aircraft's exit delay then runs before V leaves the seat) and closes 4 s after an exit in the air.
// Build 23 (2026-11-29, test report after the first run of builds 19-22: "double tap K ... didn't move the AV to V's feet but
// rather landed on the street", "when it lands it makes some clunky noise like its hitting something and the door is
// not opening automatically (its inconsistent)"; the debug log was off, so there is no log of that run). A fetch that
// finds no room at V's feet says so, with the reason and the distance. TEMPORARY: the fetch, landing-spot, touchdown,
// resting-height, obstacle, door and crew lines are written with the debug log off too (LogAlways), plus a door
// trace (TickDoor). The follower twitch V saw in that run is AMM's: the follower code is build 22's.
// Build 22 (2026-11-29, code review of build 21): the follower code reworked. Hooks, input and
// Despawn only set request fields, TickCrew does every list write (the hooks run on job threads). Getting out is two
// steps: unmount, then the teleport once V stands outside and is at the exit point; the spots are checked (not in the
// hull, ground under them, nothing between V and them). After an air exit V must stand still on something for 0.5 s.
// A send-away waits until they are out. Wreck and lost pilot seat take them out too. Boarding orders are cancelled
// when they are no longer wanted. Dead or despawned followers no longer hold a seat.
// Build 21 (2026-11-28, design goal: "will followers allied npcs jump in the AV as well"): when V boards the charter, followers
// within 20 m (AI role Follower with V as the target: AMM companions, Salvage androids, quest followers) are seated
// in the free passenger seats (never the pilot seat, never V's seat), instantly; at 1.5 s anyone not seated gets a
// low-level mount. Out on the ground: they are taken out and stood behind V. Out in the air: they stay aboard until V
// is on the ground, then the same. Sent away / despawned with them aboard: taken out next to V first (ReleaseCrew).
// Mod Settings Flight > "Followers come along" (default on).
// Build 20 (2026-11-28, test report: "still coming a bit too close to the ground which makes it twitch", "if there is some
// obstacle on the ground the AV will stop mid air before touching the obstacle"): handed back at its resting height
// (per model, one odd reading ignored) instead of sinking until the hull stops (the springs then pushed it up);
// ObstacleGuard stops every descent 1 m over a car / NPC / prop under the hull and moves to a clear spot after 6 s;
// FindSpot and the autopilot's spot search reject spots with something standing on them (RayAny).
// Build 19 (2026-11-28): the charter lands with its door side (left) towards V, the hull side about 3 m from V's
// feet, on the flattest ground there (FindSpot); it turns to that heading high up and comes straight down. Touchdown by
// gear contact (Touchdown), not by a remembered resting height: no more creeping / twitching just above the ground.
// The front-left door opens when V walks up and closes when V walks off or the AV takes off. Getting out in the air
// drops V beside the hull (it used to leave V on the roof). Double tap of the call key on foot = "come to me": the AV
// comes from where it holds in the air or from where it landed (OnCallDoubleTap); the single tap is gone.
// Build 18 (2026-11-26): the board key seats V in the seat from Mod Settings ("Your seat", default back right) and V
// flies the charter from there; right-hand seats get out on the right; take-off switches the vehicle on as well.
// Build 16 (2026-11-23, bug hunt minors): a pad with the radio / vehicle list or a menu open no longer flies (stick and A
// neutral), call / board / pilot keys changed in Mod Settings apply at once, the "holding until you are on foot" note
// shows for every charter, an abandoned or destroyed charter's bill shares one message with the reason, the restored
// bill from the last session shows on the panel, and the stale "L3 + R3" gamepad call text is gone (removed 2026-11-22).
// Build 15 (2026-11-23): send-away climbs above the tallest known building on its way out (height map, 500 m ahead,
// + 25 m) before it flies off, and stops to climb whenever a known building is less than 20 m under it 150 m ahead.
// Build 14 flew level at 60 m over the ground with no obstacle check ("departure aborted" = building hit).
//   Call (hold the call key on foot) -> quote -> hold again: paid -> en route (ETA from the nearest AV pad)
//   -> the AV flies in and lands on an open spot near V -> board -> fly -> land -> get out -> send away (hold)
//   -> it climbs out and leaves; flight time and fuel burned are billed.
//   The NCPD Night Hunter (Oranje3 Night Hunter Quest) flies with the same controller when V drives it.
// Ticks only while an AV exists or V pilots a flyable vehicle; otherwise nothing runs.
module CyberslopAVFlight

@if(ModuleExists("CyberslopCashflow"))
import CyberslopCashflow.*
@if(ModuleExists("VehicleMileage.Runtime"))
import VehicleMileage.Runtime.*

@if(ModuleExists("CyberslopCashflow"))
func AVF_TagCashflow(gi: GameInstance, detail: String) -> Void { CashflowBook.TagNow(gi, CashflowCat.Vehicle(), detail, 3.0); }
@if(!ModuleExists("CyberslopCashflow"))
func AVF_TagCashflow(gi: GameInstance, detail: String) -> Void {}

// Vehicle Mileage would run its car fuel model (12 L/100 km, 40 L tank) on the charter AV: put it on its ignore list.
@if(ModuleExists("VehicleMileage.Runtime"))
func AVF_IgnoreInMileage(gi: GameInstance) -> Void {
  let vm: ref<VMRuntimeSystem> = GameInstance.GetScriptableSystemsContainer(gi).Get(n"VehicleMileage.Runtime.VMRuntimeSystem") as VMRuntimeSystem;
  if IsDefined(vm) {
    vm.SetCurrentIgnored(true);
  };
}
@if(!ModuleExists("VehicleMileage.Runtime"))
func AVF_IgnoreInMileage(gi: GameInstance) -> Void {}

public enum AVFState {
  None = 0,
  Quoted = 1,
  EnRoute = 2,
  Arriving = 3,
  Parked = 4,
  Piloting = 5,
  Departing = 6,
  Wreck = 7
}

public class AVFWatch extends DelayCallback {
  public let sys: wref<AVFSystem>;

  public func Call() -> Void {
    if IsDefined(this.sys) {
      this.sys.Watch();
    };
  }
}

public class AVFTick extends DelayCallback {
  public let sys: wref<AVFSystem>;
  public let gen: Int32;

  public func Call() -> Void {
    if IsDefined(this.sys) {
      this.sys.Tick(this.gen);
    };
  }
}

public class AVFRestoredBill extends DelayCallback {
  public let sys: wref<AVFSystem>;

  public func Call() -> Void {
    if IsDefined(this.sys) {
      this.sys.SettleRestored();
    };
  }
}

public class AVFMileageCall extends DelayCallback {
  public let gi: GameInstance;

  public func Call() -> Void {
    AVF_IgnoreInMileage(this.gi);
  }
}

public class AVFSystem extends ScriptableSystem {
  private let m_gi: GameInstance;
  private let m_settings: ref<AVFSettings>;
  private let m_input: ref<AVFInput>;
  private let m_flight: ref<AVFFlight>;
  private let m_hud: ref<AVFHud>;
  private let m_models: array<ref<AVFModel>>;
  private let m_cmd: ref<AVFCmd>;
  private let m_ticking: Bool;
  private let m_lastTime: Float;
  private let m_lastET: EngineTime;
  private let m_tickN: Int32;
  private let m_watchN: Int32;
  private let m_tickLogT: Float;
  private let m_fallback: Bool;
  private let m_watching: Bool;
  private let m_tickGen: Int32;      // only the newest tick chain runs (the watchdog may start a second one)
  private let m_t0: EngineTime;      // clock base, see Now()
  private let m_t0Set: Bool;
  private let m_glideZ0: Float;      // arrival glide: height and distance of the spawn point over the approach point
  private let m_glideD0: Float;
  private let m_blockT: Float;       // seconds of blocked descent (touchdown test)
  private let m_blockZ: Float;       // lowest height of the current blocked-descent window
  private let m_blockOn: Bool;
  private let m_engineChkT: Float;
  private let m_hadPilot: Bool;      // a pilot seat is active (the wref alone cannot tell "gone" from "never")
  private let m_pilotT: Float;       // seconds in the pilot seat
  private let m_lostT: Float;        // seconds V has not been mounted while the pilot seat is active
  private let m_auto: ref<AVFAutopilot>;
  private let m_apLatch: Bool;       // the autopilot key is still held from the last toggle
  private let m_domeT: Float;        // countdown to the crystal dome after boarding
  private let m_domeOn: Bool;
  private let m_partsT: Float;       // second pass of the component placement after a spawn
  private let m_engineLogged: Bool;

  // charter
  private let m_state: AVFState;
  private let m_model: ref<AVFModel>;
  private let m_avID: EntityID;
  private let m_quoteCost: Int32;
  private let m_quoteFerryL: Float;
  private let m_quoteUntil: Float;
  private let m_quoteEta: Float;
  private let m_depot: Vector4;
  private let m_etaAt: Float;
  private let m_spot: Vector4;
  private let m_approach: Vector4;
  private let m_departDir: Vector4;
  // build 15: departure obstacle check (height map columns along m_departDir)
  private let m_departMap: ref<AVFHeights>;
  private let m_departTopZ: Float;
  private let m_departScanT: Float;
  private let m_departBlocked: Bool;
  private let m_departBlockedT: Float;
  private let m_phase: Int32;
  private let m_phaseT: Float;
  private let m_spawnWait: Float;
  private let m_noSpotNotified: Bool;
  private let m_retryAt: Float;
  private let m_rentS: Float;
  private let m_fuelL: Float;
  private let m_awayT: Float;
  private let m_wreckT: Float;
  private let m_mileageDone: Bool;
  private let m_exitTeleport: Bool;
  private let m_exitAir: Bool;       // build 19: that exit was in the air: V is dropped beside the hull
  private let m_seatRight: Bool;     // build 18: V boarded a right-hand seat (exit point mirrored)
  private let m_spotFwd: Vector4;    // build 19: heading the arrival lands with (door side towards V)
  private let m_doorT: Float;        // build 19: door check cooldown
  private let m_tdOn: Bool;          // build 19: touchdown contact test (see Touchdown)
  private let m_tdRef: Float;
  private let m_tdStall: Float;
  private let m_tdSteady: Float;
  private let m_tdTraceT: Float;     // build 25, TEMPORARY: landing trace (TdTrace)
  private let m_tdAfterT: Float;
  private let m_tdAfterLogT: Float;
  private let m_tdWhy: Int32;        // build 24: which test ended the landing (1 resting height, 2 below it, 3 contact)
  private let m_exitDoorReq: Bool;   // build 24: V started getting out (set by the hook, served by the tick)
  private let m_exitDoorT: Float;    // build 24: door opened for an exit that has not happened yet: closes again after this
  private let m_doorAirT: Float;     // build 24: door left open after an exit in the air: closes after this
  private let m_restBy: array<Float>;     // build 20: resting height per model index (-1 = not measured, see RestFor)
  private let m_restCand: array<Float>;   // build 20: a different reading seen once (taken when the next one agrees)
  private let m_anyFilter: QueryFilter;   // build 20: RayAny's collision groups
  private let m_obT: Float;               // build 20: obstacle probe (ObstacleGuard)
  private let m_obOn: Bool;
  private let m_obTop: Float;
  private let m_obHoldT: Float;
  private let m_obNotified: Bool;
  private let m_obSelfLogged: Bool;
  private let m_restMeasureT: Float;
  private persistent let p_open: Bool;
  private persistent let p_due: Int32;
  private let m_restoredDue: Int32;
  private let m_holdNotified: Bool;
  private let m_billPrefix: String;   // build 16: reason shown in front of the next bill
  private let m_saveT: Float;

  // pilot (charter AV or Night Hunter)
  private let m_pilotVeh: wref<VehicleObject>;
  private let m_pilotModel: ref<AVFModel>;
  private let m_isNH: Bool;
  private let m_airborne: Bool;
  private let m_airT: Float;
  private let m_takeoffT: Float;
  private let m_nhRest: Float;
  private let m_vSet: Float;
  private let m_zeroLatch: Bool;
  private let m_steer: Float;
  private let m_lift: Float;
  private let m_blocked: Bool;
  private let m_hintUntil: Float;
  private let m_hintKey: Int32;
  private let m_hudT: Float;
  private let m_audioT: Float;
  private let m_volSent: Float;
  private let m_thrustSent: Float;
  private let m_speedSent: Float;
  private let m_sideSent: Float;
  private let m_rotSent: Float;
  private let m_lastFootPad: Bool;
  private let m_engineOffT: Float;
  private let m_radioDone: Bool;
  private let m_radioToken: ref<ResourceToken>;
  private let m_pilotID: EntityID;

  // build 21 / 22: followers aboard the charter. Only TickCrew writes the list.
  private let m_crew: array<ref<AVFCrew>>;
  // build 23: FindSpot's report on the spots at V's feet
  private let m_spotWhy: Int32;
  private let m_spotFar: Bool;
  private let m_doorTrace: Int32;      // build 23, TEMPORARY: last door state + range logged (TickDoor)
  private let m_spotTop: Int32;        // the most frequent refusal, SpotLabel()
  private let m_spotFetch: Bool;       // FindSpot runs for a double tap: its report goes to the log with the debug log off too
  private let m_crewBoardReq: Bool;    // build 22: asked by the mount hook, done by TickCrew
  private let m_crewBoardSlot: CName;
  private let m_crewExitReq: Int32;    // build 22: 0 none, 1 out now, 2 V got out in the air
  private let m_crewWhy: Int32;        // reason code of the exit, CrewWhy()
  private let m_crewReadyT: Float;     // getting out: how long V has been outside and at the exit point
  private let m_crewForced: Bool;      // getting out: the low-level unmount at 0.5 s is done
  private let m_crewGroundT: Float;    // after an air exit: how long V has stood still on something
  private let m_crewLastZ: Float;
  private let m_crewAfter: Bool;       // a send-away waits for the followers to get out
  private let m_crewAfterAbandoned: Bool;
  private let m_crewState: Int32;    // 0 none, 1 aboard, 2 V out in the air (waits for V on the ground), 3 getting out
  private let m_crewT: Float;
  private let m_crewCheck: Bool;     // the 1.5 s seated check is still due

  // hover hold: an aircraft V left in the air (charter or Night Hunter) stops and holds its position unmanned
  // until it is boarded again, sent away, destroyed, or another aircraft needs the (single) flight controller
  private let m_hoverOn: Bool;
  private let m_hoverVeh: wref<VehicleObject>;
  private let m_hoverID: EntityID;
  private let m_hoverModel: ref<AVFModel>;
  private let m_hoverNH: Bool;
  private let m_hoverChkT: Float;
  private let m_hoverLand: Bool;     // the held aircraft is flying to V (build 19: double tap of the call key)

  // ---------------------------------------------------------------- lifecycle

  private func OnAttach() -> Void {
    this.m_gi = this.GetGameInstance();
    this.m_settings = AVFSettings.Get(this.m_gi);
    this.m_models = AVFData.Models();
    this.m_cmd = new AVFCmd();
    this.m_flight = new AVFFlight();
    this.m_flight.Init(this.m_gi);
    this.m_hud = new AVFHud();
    this.m_hud.Init(this.m_gi);
    this.m_input = new AVFInput();
    this.m_input.Init(this.m_gi, this, this.m_settings);
    // build 20: resting height per model; the Excalibur's measured value to start with (see RestFor)
    let n: Int32 = ArraySize(this.m_models);
    ArrayResize(this.m_restBy, n);
    ArrayResize(this.m_restCand, n);
    let i: Int32 = 0;
    while i < n {
      this.m_restBy[i] = -1.0;
      this.m_restCand[i] = -1.0;
      i += 1;
    };
    if n > 0 {
      this.m_restBy[0] = 0.66;
    };
    QueryFilter.AddGroup(this.m_anyFilter, n"Static");
    QueryFilter.AddGroup(this.m_anyFilter, n"Terrain");
    QueryFilter.AddGroup(this.m_anyFilter, n"Dynamic");
    QueryFilter.AddGroup(this.m_anyFilter, n"Vehicle");
    QueryFilter.AddGroup(this.m_anyFilter, n"Tank");
    QueryFilter.AddGroup(this.m_anyFilter, n"AI");
    QueryFilter.AddGroup(this.m_anyFilter, n"Destructible");
    QueryFilter.AddGroup(this.m_anyFilter, n"Collider");
    QueryFilter.AddGroup(this.m_anyFilter, n"Ragdoll");
    this.m_auto = new AVFAutopilot();
    this.m_auto.Init(this.m_gi);
  }

  private func OnDetach() -> Void {
    this.Shutdown();
  }

  private func OnRestored(saveVersion: Int32, gameVersion: Int32) -> Void {
    // A charter that was open when the save was made: the aircraft is gone (never saved), the meter is
    // settled a few seconds after the player is back (the wallet is not readable this early).
    if this.p_open {
      this.m_restoredDue = this.p_due;
      this.p_open = false;
      this.p_due = 0;
    };
  }

  private func OnPlayerAttach(request: ref<PlayerAttachRequest>) -> Void {
    if !IsDefined(this.m_settings) {
      this.m_settings = AVFSettings.Get(this.m_gi);
      this.Log("diag settings were missing at attach, now " + ToString(IsDefined(this.m_settings)));
      this.m_input.SetSettings(this.m_settings);
    };
    this.m_t0Set = false;
    this.m_hud.Forget();
    this.m_input.StartFoot();
    GameInstance.GetDynamicEntitySystem().DeleteTagged(n"CyberslopAVFlight");
    if this.m_restoredDue > 0 {
      let cb: ref<AVFRestoredBill> = new AVFRestoredBill();
      cb.sys = this;
      GameInstance.GetDelaySystem(this.m_gi).DelayCallback(cb, 5.0, false);
    };
    this.Log("1.0.0 ready (" + IntToString(ArraySize(this.m_models)) + " models)");
    this.EnsureRadio();
  }

  // The aircraft's audio entry gets a car radio receiver (Radio.reds). Tried at attach, again before a
  // spawn and at boarding if the metadata was not loaded yet.
  private func EnsureRadio() -> Void {
    if this.m_radioDone {
      return;
    };
    let r: String = AVFRadio.Enable(this.m_radioToken);
    this.m_radioDone = StrBeginsWith(r, "on") || Equals(r, "already on");
    this.Log("radio receiver: " + r);
  }

  public func SettleRestored() -> Void {
    let due: Int32 = this.m_restoredDue;
    this.m_restoredDue = 0;
    if due <= 0 {
      return;
    };
    let paid: Int32 = this.TakeMoney(due, "AV charter (previous session)");
    this.Log("open charter from the save billed " + IntToString(paid) + " of " + IntToString(due));
    this.m_hud.Message("AV charter from your last session settled: " + AVFSystem.Eddies(paid) + " eb", 6.0);
    this.StartTick();   // build 16: the panel shows it and ages it (NeedsTick runs while a message is up)
  }

  // build 16: keys changed in Mod Settings: re-register the raw key callbacks that are on now
  public func OnKeysChanged() -> Void {
    if !IsDefined(this.m_input) {
      return;
    };
    let foot: Bool = this.m_input.IsFootOn();
    let pilot: Bool = this.m_input.IsPilotOn();
    if foot {
      this.m_input.StopFoot();
      this.m_input.StartFoot();
    };
    if pilot {
      this.m_input.StopPilot();
      this.m_input.StartPilot();
    };
    this.Log("Mod Settings changed: key callbacks re-registered (foot " + ToString(foot) + ", pilot " + ToString(pilot) + ")");
  }

  private func OnPlayerDetach(request: ref<PlayerDetachRequest>) -> Void {
    this.Shutdown();
  }

  private func Shutdown() -> Void {
    if this.m_blocked {
      this.SetBlocked(false);
    };
    if IsDefined(this.m_input) {
      this.m_input.StopPilot();
      this.m_input.StopFoot();
    };
    if IsDefined(this.m_flight) && this.m_flight.bound {
      this.m_flight.Release();
    };
    this.m_ticking = false;
    this.m_state = AVFState.None;
    this.m_pilotVeh = null;
    this.m_airborne = false;
    this.m_hoverOn = false;
    this.m_hoverVeh = null;
    this.m_hoverLand = false;
  }

  // Codeware input callbacks land here (system target, as in the mods whose key listeners are known to work).
  private cb func OnAVFFootKey(event: ref<KeyInputEvent>) -> Void {
    if IsDefined(this.m_input) {
      this.m_input.FootKey(event);
    };
  }

  private cb func OnAVFPilotKey(event: ref<KeyInputEvent>) -> Void {
    if IsDefined(this.m_input) {
      this.m_input.PilotKey(event);
    };
  }

  private cb func OnAVFPilotAxis(event: ref<AxisInputEvent>) -> Void {
    if IsDefined(this.m_input) {
      this.m_input.PilotAxis(event);
    };
  }

  public static func Get(gi: GameInstance) -> ref<AVFSystem> {
    return GameInstance.GetScriptableSystemsContainer(gi).Get(n"CyberslopAVFlight.AVFSystem") as AVFSystem;
  }

  public static func LogLine(gi: GameInstance, s: String) -> Void {
    let st: ref<AVFSettings> = AVFSettings.Get(gi);
    if IsDefined(st) && st.debugLog {
      FTLog("[AVFlight] " + s);
    };
  }

  private func Log(s: String) -> Void {
    AVFSystem.LogLine(this.m_gi, s);
  }

  // build 23: a few lines that are written with the debug log off too (one per fetch, the follower trace)
  private func LogAlways(s: String) -> Void {
    FTLog("[AVFlight] " + s);
  }

  // Seconds since the player attached. Never the raw sim time as a Float: on a long save (1.06e6 s) that only
  // resolves 0.125 s, which broke tap / hold timing and the frame time.
  public func Now() -> Float {
    let t: EngineTime = GameInstance.GetSimTime(this.m_gi);
    if !this.m_t0Set {
      this.m_t0 = t;
      this.m_t0Set = true;
    };
    return EngineTime.ToFloat(t - this.m_t0);
  }

  private func StartTick() -> Void {
    if this.m_ticking {
      return;
    };
    this.m_ticking = true;
    this.m_lastTime = this.Now();
    this.m_lastET = GameInstance.GetSimTime(this.m_gi);
    this.m_tickN = 0;
    this.m_watchN = 0;
    this.m_tickLogT = 0.0;
    this.m_tickGen += 1;
    this.Log("diag3 tick start state=" + IntToString(EnumInt(this.m_state)) + " gen=" + IntToString(this.m_tickGen));
    this.QueueTick();
    if !this.m_watching {
      this.m_watching = true;
      this.QueueWatch();
    };
  }

  private func QueueTick() -> Void {
    let cb: ref<AVFTick> = new AVFTick();
    cb.sys = this;
    cb.gen = this.m_tickGen;
    // Timed, not DelayCallbackNextFrame: a next-frame callback queued from inside a next-frame callback never
    // fired (log 2026-11-22: "tick STALLED at n=1"); the timed chain ran until the spawn.
    GameInstance.GetDelaySystem(this.m_gi).DelayCallback(cb, this.IdleTick() ? 0.25 : 0.016, false);
  }

  // Nothing flies and nobody sits in an aircraft (en route, parked, wreck, a message showing): 4 ticks a second do.
  private func IdleTick() -> Bool {
    return !this.m_flight.engaged && !IsDefined(this.m_pilotVeh) && !this.m_hadPilot && this.m_crewState < 2 && !this.m_crewBoardReq;
  }

  private func QueueWatch() -> Void {
    let cb: ref<AVFWatch> = new AVFWatch();
    cb.sys = this;
    GameInstance.GetDelaySystem(this.m_gi).DelayCallback(cb, 1.0, false);
  }

  // Once a second while the tick should run: a tick that made no progress is restarted on timed callbacks.
  public func Watch() -> Void {
    if !this.m_ticking {
      this.m_watching = false;
      return;
    };
    if this.m_tickN == this.m_watchN {
      this.m_fallback = true;
      this.m_tickGen += 1;   // a late callback of the old chain is ignored
      this.Log("diag3 tick STALLED at n=" + IntToString(this.m_tickN) + " state=" + IntToString(EnumInt(this.m_state)) + ": restarted");
      this.QueueTick();
    };
    this.m_watchN = this.m_tickN;
    this.QueueWatch();
  }

  private func NeedsTick() -> Bool {
    if IsDefined(this.m_pilotVeh) || this.m_hadPilot || this.m_hoverOn {
      return true;
    };
    if this.m_crewState != 0 || this.m_crewExitReq != 0 || this.m_crewBoardReq {
      return true;   // build 22: followers still to be seated or taken out
    };
    if this.m_hud.msgLeft > 0.0 {
      return true;
    };
    return NotEquals(this.m_state, AVFState.None) && NotEquals(this.m_state, AVFState.Quoted);
  }

  // ---------------------------------------------------------------- helpers

  public static func Eddies(n: Int32) -> String {
    let neg: Bool = n < 0;
    let v: Int32 = neg ? -n : n;
    let s: String = "";
    while v >= 1000 {
      let part: Int32 = v % 1000;
      let p: String = IntToString(part);
      if part < 10 {
        p = "00" + p;
      } else {
        if part < 100 {
          p = "0" + p;
        };
      };
      s = "," + p + s;
      v = v / 1000;
    };
    s = IntToString(v) + s;
    return neg ? "-" + s : s;
  }

  private func Clock(sec: Float) -> String {
    let t: Int32 = RoundF(MaxF(sec, 0.0));
    let ss: Int32 = t % 60;
    return IntToString(t / 60) + ":" + (ss < 10 ? "0" : "") + IntToString(ss);
  }

  private func ModelForSetting() -> ref<AVFModel> {
    let i: Int32 = EnumInt(this.m_settings.charter);
    if i < 0 || i >= ArraySize(this.m_models) || this.m_models[i].kind == 2 {
      i = 0;
    };
    return this.m_models[i];
  }

  private func NightHunterModel() -> ref<AVFModel> {
    for m in this.m_models {
      if m.kind == 2 {
        return m;
      };
    };
    return null;
  }

  private func VmaxEff(m: ref<AVFModel>) -> Float {
    return m.vmax * Cast<Float>(this.m_settings.speedLimit) / 100.0;
  }

  private func Player() -> ref<PlayerPuppet> {
    return GetPlayer(this.m_gi);
  }

  private func PlayerInVehicle() -> Bool {
    let p: ref<PlayerPuppet> = this.Player();
    return IsDefined(p) && VehicleComponent.IsMountedToVehicle(this.m_gi, p);
  }

  private func Wallet() -> Int32 {
    let p: ref<PlayerPuppet> = this.Player();
    if !IsDefined(p) {
      return 0;
    };
    return GameInstance.GetTransactionSystem(this.m_gi).GetItemQuantity(p, MarketSystem.Money());
  }

  // Takes up to `amount` from the wallet, returns what was taken.
  private func TakeMoney(amount: Int32, detail: String) -> Int32 {
    let p: ref<PlayerPuppet> = this.Player();
    if !IsDefined(p) || amount <= 0 {
      return 0;
    };
    let take: Int32 = Min(amount, this.Wallet());
    if take <= 0 {
      return 0;
    };
    AVF_TagCashflow(this.m_gi, detail);
    GameInstance.GetTransactionSystem(this.m_gi).RemoveItem(p, MarketSystem.Money(), take);
    return take;
  }

  private func AV() -> ref<VehicleObject> {
    if !EntityID.IsDefined(this.m_avID) {
      return null;
    };
    return GameInstance.FindEntityByID(this.m_gi, this.m_avID) as VehicleObject;
  }

  private func LocalToWorld(veh: ref<VehicleObject>, off: Vector3) -> Vector4 {
    let p: Vector4 = veh.GetWorldPosition();
    let f: Vector4 = veh.GetWorldForward();
    let r: Vector4 = veh.GetWorldRight();
    let u: Vector4 = veh.GetWorldUp();
    return new Vector4(p.X + r.X * off.X + f.X * off.Y + u.X * off.Z, p.Y + r.Y * off.X + f.Y * off.Y + u.Y * off.Z, p.Z + r.Z * off.X + f.Z * off.Y + u.Z * off.Z, 1.0);
  }

  private func HDist(a: Vector4, b: Vector4) -> Float {
    let dx: Float = a.X - b.X;
    let dy: Float = a.Y - b.Y;
    return SqrtF(dx * dx + dy * dy);
  }

  private func Ray(from: Vector4, to: Vector4, out hit: TraceResult) -> Bool {
    return GameInstance.GetSpatialQueriesSystem(this.m_gi).SyncRaycastByCollisionPreset(from, to, n"World Static", hit, true, false) && TraceResult.IsValid(hit);
  }

  private func CallKeyName() -> String {
    return this.KeyLabel(this.m_settings.keyCall);   // build 16: the L3 + R3 chord was removed (2026-11-22)
  }

  private func KeyLabel(k: EInputKey) -> String {
    let s: String = NameToString(EnumValueToName(n"EInputKey", Cast<Int64>(EnumInt(k))));
    if StrBeginsWith(s, "IK_") {
      s = StrMid(s, 3);
    };
    if Equals(s, "LControl") {
      return "L-Ctrl";
    };
    if Equals(s, "LShift") {
      return "L-Shift";
    };
    return s;
  }

  // ---------------------------------------------------------------- calling

  public func OnCallHold() -> Void {
    if this.PlayerInVehicle() {
      return;
    };
    this.m_lastFootPad = this.m_input.lastPad;
    let now: Float = this.Now();
    switch this.m_state {
      case AVFState.None:
        this.MakeQuote();
        break;
      case AVFState.Quoted:
        if now <= this.m_quoteUntil {
          this.Confirm();
        } else {
          this.MakeQuote();
        };
        break;
      case AVFState.EnRoute:
        this.m_state = AVFState.None;
        this.p_open = false;
        this.m_hud.Message("Dispatch cancelled. The dispatch fee is not refunded.", 5.0);
        this.Log("cancelled en route");
        break;
      case AVFState.Arriving:
      case AVFState.Parked:
        this.SendAway("sent away");
        break;
      default:
        break;
    };
    this.StartTick();   // the tick also shows the message on the mod's own panel
  }

  // Build 19 (2026-11-28): DOUBLE tap of the call key on foot = "come to me". The AV holding in the air, or the
  // charter standing landed somewhere else, flies to V and lands at V's feet with its door side towards V (FindSpot).
  // Flown unmanned by TickHover: the autopilot's route (StartFetch: fixed spot + heading), the contact touchdown.
  // Double tap again while it comes: it stops and holds in the air. Replaces build 14's single tap (it landed 14-32 m
  // away, or under itself; the single tap does nothing now). No open spot at V's feet: it stays where it is.
  public func OnCallDoubleTap() -> Void {
    let p: ref<PlayerPuppet> = this.Player();
    if !IsDefined(p) || this.PlayerInVehicle() {
      return;
    };
    let keyName: String = this.KeyLabel(this.m_settings.keyCall);
    if this.m_hoverOn && this.m_hoverLand {
      this.m_hoverLand = false;
      this.m_auto.Stop();
      this.m_hud.Message("Your " + this.m_hoverModel.name + " holds its position. Come to me: double tap " + keyName + ".", 4.0);
      this.LogAlways("fetch called off by V: holding in the air");
      this.StartTick();
      return;
    };
    let veh: ref<VehicleObject>;
    let m: ref<AVFModel>;
    let fromGround: Bool = false;
    if this.m_hoverOn {
      veh = this.m_hoverVeh;
      m = this.m_hoverModel;
    } else {
      if Equals(this.m_state, AVFState.EnRoute) || Equals(this.m_state, AVFState.Arriving) {
        this.m_hud.Message("Your " + this.m_model.name + " is already on its way to you.", 4.0);
        this.StartTick();
        return;
      };
      if Equals(this.m_state, AVFState.Parked) {
        veh = this.AV();
        m = this.m_model;
        fromGround = true;
      };
    };
    if !IsDefined(veh) || !IsDefined(m) {
      if Equals(this.m_state, AVFState.None) {
        this.m_hud.Message("No AV out. Call one: hold " + keyName + ".", 4.0);
        this.StartTick();
      };
      return;
    };
    if fromGround && this.NearEntry(veh, p) {
      this.m_hud.Message("Your " + m.name + " is right here. Board: " + this.KeyLabel(this.m_settings.keyBoard) + ".", 4.0);
      this.StartTick();
      return;
    };
    let spot: Vector4;
    let fwd: Vector4;
    this.m_spotFetch = true;
    let gotSpot: Bool = this.FindSpot(m, spot, fwd);
    this.m_spotFetch = false;
    if !gotSpot {
      this.m_hud.Message("No open, flat spot at your feet for your " + m.name + ". Step into the open and double tap " + keyName + " again.", 6.0);
      this.LogAlways("fetch: no landing spot near V");
      this.StartTick();
      return;
    };
    if fromGround {
      // lift off from where it landed: the controller flies it unmanned, like an aircraft V left in the air
      if !this.m_flight.Bind(veh, m) {
        return;
      };
      this.CloseDoor(veh);
      this.m_flight.Engage();
      veh.TurnVehicleOn(true);
      veh.TurnEngineOn(true);
      this.m_thrustSent = -1.0;
      this.m_volSent = -100.0;
      if !this.StartHover(veh, m, false) {
        this.m_flight.Disengage();
        veh.TurnEngineOn(false);
        this.LogAlways("fetch: the flight controller did not take it");
        return;
      };
    };
    let pos: Vector4 = veh.GetWorldPosition();
    this.m_flight.UpdateAGL(0.0, true);
    this.m_auto.StartFetch(spot, fwd, pos, this.m_flight, m);
    this.m_hoverLand = true;
    this.m_blockOn = false;
    this.m_blockT = 0.0;
    this.ResetTouchdown();
    this.m_awayT = 0.0;
    if this.m_spotFar {
      // build 23 (2026-11-29, design goal: "didn't move the AV to V's feet but rather landed on the street"): say so, and why
      let note: String = this.SpotLabel(this.m_spotTop);
      this.m_hud.Message("No room for your " + m.name + " at your feet" + (StrLen(note) > 0 ? " (" + note + ")" : "") + ". It lands " + IntToString(RoundF(this.HDist(spot, p.GetWorldPosition()))) + " m from you.", 7.0);
    } else {
      this.m_hud.Message("Your " + m.name + " is coming to you.", 5.0);
    };
    this.LogAlways("fetch: " + (fromGround ? "from the ground" : "from the air") + ", spot " + FloatToStringPrec(this.HDist(spot, p.GetWorldPosition()), 1) + " m from V (hull centre), " + FloatToStringPrec(this.HDist(spot, pos), 0) + " m to fly, now at " + FloatToStringPrec(pos.Z, 0) + " m, spot at " + FloatToStringPrec(spot.Z, 0) + " m");
    this.StartTick();
  }

  private func NearestPad(p: Vector4) -> Vector4 {
    let pads: array<Vector4> = AVFData.Pads();
    let best: Vector4 = new Vector4(p.X + 3000.0, p.Y, p.Z + 60.0, 1.0);
    let bestD: Float = 1000000.0;
    for q in pads {
      let d: Float = this.HDist(p, q);
      if d < bestD && d > 150.0 {
        bestD = d;
        best = q;
      };
    };
    return best;
  }

  private func MakeQuote() -> Void {
    let p: ref<PlayerPuppet> = this.Player();
    if !IsDefined(p) {
      return;
    };
    let m: ref<AVFModel> = this.ModelForSetting();
    let pos: Vector4 = p.GetWorldPosition();
    this.m_depot = this.NearestPad(pos);
    let dist: Float = this.HDist(pos, this.m_depot);
    let cruise: Float = 0.7 * this.VmaxEff(m);
    let ferryMin: Float = 2.0 * dist / cruise / 60.0;
    this.m_quoteFerryL = m.burnCruise * ferryMin + m.burnHover * 2.0;
    let fee: Float = m.dispatch * this.m_settings.priceScale;
    let fuel: Float = this.m_quoteFerryL * this.m_settings.fuelPrice;
    this.m_quoteCost = RoundF(fee + fuel);
    this.m_quoteEta = ClampF(dist / cruise + 30.0, 40.0, 300.0);
    this.m_quoteUntil = this.Now() + 15.0;
    this.m_model = m;
    this.m_state = AVFState.Quoted;
    this.m_hud.Message(m.name + " charter: " + AVFSystem.Eddies(this.m_quoteCost) + " eb (dispatch " + AVFSystem.Eddies(RoundF(fee)) + " + ferry fuel " + AVFSystem.Eddies(RoundF(fuel)) + ", " + FloatToStringPrec(dist / 1000.0, 1) + " km). ETA " + this.Clock(this.m_quoteEta) + ". Hold " + this.CallKeyName() + " again to confirm.", 8.0);
    this.Log("quote " + m.name + " " + IntToString(this.m_quoteCost) + " eb, depot " + FloatToStringPrec(dist, 0) + " m, ferry " + FloatToStringPrec(this.m_quoteFerryL, 0) + " L");
  }

  private func Confirm() -> Void {
    let m: ref<AVFModel> = this.m_model;
    let reserve: Int32 = RoundF(m.rentPerHour * this.m_settings.priceScale / 12.0 + m.burnCruise * 5.0 * this.m_settings.fuelPrice);
    let need: Int32 = this.m_quoteCost + reserve;
    if this.Wallet() < need {
      this.m_state = AVFState.None;
      this.m_hud.Message("Dispatcher: insufficient funds. You need " + AVFSystem.Eddies(need) + " eb (call + 5 minutes of flight).", 6.0);
      this.Log("declined, wallet " + IntToString(this.Wallet()) + " < " + IntToString(need));
      return;
    };
    let paid: Int32 = this.TakeMoney(this.m_quoteCost, "AV charter " + m.name);
    this.m_state = AVFState.EnRoute;
    this.m_holdNotified = false;   // build 16: the "holding until you are on foot" note once per charter
    this.m_etaAt = this.Now() + this.m_quoteEta;
    this.m_rentS = 0.0;
    this.m_fuelL = 0.0;
    this.m_awayT = 0.0;
    this.m_mileageDone = false;
    this.m_noSpotNotified = false;
    this.m_retryAt = 0.0;
    this.p_open = true;
    this.p_due = 0;
    this.m_hud.Message(m.name + " dispatched, " + AVFSystem.Eddies(paid) + " eb paid. ETA " + this.Clock(this.m_quoteEta) + ". Stay in the open.", 6.0);
    this.Log("dispatched " + m.name + ", paid " + IntToString(paid));
    this.StartTick();
  }

  // Build 19 (2026-11-28): a landing spot at V's feet. The aircraft lands side-on to V with its door side (left,
  // DAV's door: seat_front_left on every model) towards V: hull side 3 m from V first, then 5.5 m, both at V's own
  // level; then the old rings (14 / 22 / 32 m from V, any level within 6 m). Eight directions per ring, V's facing
  // first. Each candidate: open sky over its middle and both ends, its whole footprint (the hull's real outline, not
  // a circle) on ground within 1 m; the flattest one wins, so it sits level and the door meets the ground.
  // fwd = the heading it lands with: its right side points away from V.
  private func FindSpot(m: ref<AVFModel>, out spot: Vector4, out fwd: Vector4) -> Bool {
    let p: ref<PlayerPuppet> = this.Player();
    if !IsDefined(p) {
      return false;
    };
    let pos: Vector4 = p.GetWorldPosition();
    let pf: Vector4 = p.GetWorldForward();
    let base: Float = AtanF(pf.Y, pf.X);
    let side: Float = m.width * 0.5;
    let rr: Float = MaxF(m.length, m.width) * 0.5 + 1.0;
    let radii: array<Float>;
    ArrayPush(radii, side + 3.0);
    ArrayPush(radii, side + 5.5);
    ArrayPush(radii, MaxF(14.0, rr + 6.0));
    ArrayPush(radii, MaxF(22.0, rr + 12.0));
    ArrayPush(radii, MaxF(32.0, rr + 20.0));
    let offs: array<Float>;
    ArrayPush(offs, 0.0);
    ArrayPush(offs, 0.785);
    ArrayPush(offs, -0.785);
    ArrayPush(offs, 1.571);
    ArrayPush(offs, -1.571);
    ArrayPush(offs, 2.356);
    ArrayPush(offs, -2.356);
    ArrayPush(offs, 3.1416);
    let found: Bool = false;
    let done: Bool = false;
    let bestScore: Float = 1000000.0;
    let bestDev: Float = 10.0;
    let bestR: Float = 0.0;
    let ri: Int32 = 0;
    // build 23: why the spots at V's feet (first two rings) were refused, CheckSpot's m_spotWhy
    let why: array<Int32>;
    ArrayResize(why, 9);
    let closeTried: Int32 = 0;
    let closeOk: Int32 = 0;
    for r in radii {
      if done {
        break;
      };
      let oi: Int32 = 0;
      for o in offs {
        let a: Float = base + o;
        let ux: Float = CosF(a);
        let uy: Float = SinF(a);
        // right = u (away from V), so forward = u turned 90 degrees to the left
        let f: Vector4 = new Vector4(-uy, ux, 0.0, 0.0);
        let s: Vector4;
        let dev: Float;
        this.m_spotWhy = 0;
        let ok: Bool = this.CheckSpot(pos.X + r * ux, pos.Y + r * uy, pos.Z, f, m, ri < 2, s, dev);
        if ri < 2 {
          closeTried += 1;
          if ok {
            closeOk += 1;
          } else {
            if this.m_spotWhy > 0 && this.m_spotWhy < 9 {
              why[this.m_spotWhy] = why[this.m_spotWhy] + 1;
            };
          };
        };
        if ok {
          let score: Float = dev * 4.0 + Cast<Float>(ri) * 0.5 + Cast<Float>(oi) * 0.05;
          if !found || score < bestScore {
            found = true;
            bestScore = score;
            bestDev = dev;
            bestR = r;
            spot = s;
            fwd = f;
          };
          if ri == 0 && dev <= 0.12 {
            done = true;   // flat, right at V's feet, in the first directions: take it
            break;
          };
        };
        oi += 1;
      };
      // close rings: the flattest of both unless the first had a flat one; the far rings: the first ring with any
      if found && (ri >= 2 || ri == 1 && bestDev <= 0.35) {
        done = true;
      };
      ri += 1;
    };
    // build 23: what stood in the way at V's feet, for the message and the log
    let top: Int32 = 0;
    let wi: Int32 = 1;
    let tally: String = "";
    while wi < 9 {
      if why[wi] > 0 {
        tally += " " + IntToString(wi) + "x" + IntToString(why[wi]);
        if top == 0 || why[wi] > why[top] {
          top = wi;
        };
      };
      wi += 1;
    };
    this.m_spotFar = !found || bestR > radii[1] + 0.1;
    this.m_spotTop = top;
    let report: String = (found ? "landing spot: hull centre " + FloatToStringPrec(bestR, 1) + " m from V, ground within " + FloatToStringPrec(bestDev, 2) + " m over the footprint" : "landing spot: none") + "; " + IntToString(closeOk) + " of " + IntToString(closeTried) + " spots at V's feet passed; refused (1 no ground, 2 slope, 3 other level, 4 roof over the middle, 5 roof over an end, 6 object in the middle, 7 object under the hull, 8 edge / drop):" + (StrLen(tally) > 0 ? tally : " none");
    if this.m_spotFetch {
      this.LogAlways(report);
    } else {
      if found {
        this.Log(report);
      };
    };
    return found;
  }

  private func SpotLabel(why: Int32) -> String {
    switch why {
      case 1:
        return "no ground";
      case 2:
        return "ground not level";
      case 3:
        return "ground on another level";
      case 4:
        return "something overhead";
      case 5:
        return "something overhead";
      case 6:
        return "something standing there";
      case 7:
        return "something standing there";
      case 8:
        return "an edge or a drop";
    };
    return "";
  }

  // DAV's collision boxes: the Valgus / Mayhem tail reaches 15 m behind the origin (nose 9.4 m); the others are
  // about symmetric.
  private func RearExt(m: ref<AVFModel>) -> Float {
    if Equals(m.key, "valgus") || Equals(m.key, "mayhem") {
      return 15.0;
    };
    return m.length * 0.5;
  }

  // One candidate (centre cx / cy, heading f). close: only ground at V's own level (+-1.2 m) counts.
  // dev = how far the ground under the footprint differs from the ground under the centre.
  private func CheckSpot(cx: Float, cy: Float, pz: Float, f: Vector4, m: ref<AVFModel>, close: Bool, out spot: Vector4, out dev: Float) -> Bool {
    let hit: TraceResult;
    if !this.Ray(new Vector4(cx, cy, pz + 20.0, 1.0), new Vector4(cx, cy, pz - 20.0, 1.0), hit) {
      this.m_spotWhy = 1;
      return false;
    };
    if hit.normal.Z < 0.94 {
      this.m_spotWhy = 2;
      return false;
    };
    if AbsF(hit.position.Z - pz) > (close ? 1.2 : 6.0) {
      this.m_spotWhy = 3;
      return false;
    };
    let gz: Float = hit.position.Z;
    let sky: TraceResult;
    if this.Ray(new Vector4(cx, cy, gz + 1.0, 1.0), new Vector4(cx, cy, gz + 120.0, 1.0), sky) {
      this.m_spotWhy = 4;
      return false;
    };
    let front: Float = m.length * 0.5 + 0.8;
    let rear: Float = this.RearExt(m) + 0.8;
    let hw: Float = m.width * 0.5 + 0.5;
    let rx: Float = f.Y;
    let ry: Float = -f.X;
    // it comes straight down: open sky over both ends too
    let e: Int32 = 0;
    while e < 2 {
      let lf: Float = e == 0 ? front * 0.85 : -rear * 0.85;
      let ex: Float = cx + f.X * lf;
      let ey: Float = cy + f.Y * lf;
      let skyE: TraceResult;
      if this.Ray(new Vector4(ex, ey, gz + 1.5, 1.0), new Vector4(ex, ey, gz + 40.0, 1.0), skyE) {
        this.m_spotWhy = 5;
        return false;
      };
      e += 1;
    };
    // build 20: nothing standing on the spot: the World Static ray above does not see cars, NPCs or props
    let mid: TraceResult;
    if this.RayAny(new Vector4(cx, cy, gz + 8.0, 1.0), new Vector4(cx, cy, gz - 1.0, 1.0), mid) && mid.position.Z - gz > 0.1 {
      this.m_spotWhy = 6;
      return false;
    };
    // the footprint, build 20: a 5 x 3 grid over the hull outline (was 6 World Static points: a car parked in the
    // middle was invisible), with the ray that sees cars, NPCs and props. Nothing more than 0.35 m over the ground
    // under the centre, no drop of more than 1 m.
    dev = 0.0;
    let k: Int32 = 0;
    while k < 15 {
      let row: Int32 = k / 3;
      let col: Int32 = k % 3;
      if row != 2 || col != 1 {
        let lf2: Float = row == 0 ? front : (row == 1 ? front * 0.5 : (row == 2 ? 0.0 : (row == 3 ? -rear * 0.5 : -rear)));
        let lr: Float = Cast<Float>(col - 1) * hw;
        let x: Float = cx + rx * lr + f.X * lf2;
        let y: Float = cy + ry * lr + f.Y * lf2;
        let h2: TraceResult;
        if !this.RayAny(new Vector4(x, y, gz + 8.0, 1.0), new Vector4(x, y, gz - 4.0, 1.0), h2) {
          this.m_spotWhy = 8;
          return false;
        };
        let dz: Float = h2.position.Z - gz;
        if dz > 0.35 {
          this.m_spotWhy = 7;
          return false;
        };
        if dz < -1.0 {
          this.m_spotWhy = 8;
          return false;
        };
        dev = MaxF(dev, AbsF(dz));
      };
      k += 1;
    };
    spot = new Vector4(cx, cy, gz, 1.0);
    return true;
  }

  // Build 20: a ray that also sees what the World Static ray does not: vehicles, NPCs, dynamic and destructible
  // props (collision groups from engine\physics\collision_groups.json). Not the player (VUnderHull covers V).
  private func RayAny(from: Vector4, to: Vector4, out hit: TraceResult) -> Bool {
    return GameInstance.GetSpatialQueriesSystem(this.m_gi).SyncRaycastByQueryFilter(from, to, this.m_anyFilter, hit, false, false) && TraceResult.IsValid(hit);
  }

  // Build 20: resting height (origin over the ground, standing on its gear) per model. The Excalibur's is 0.66 m
  // (measured 9 times in the author's game, 0.71 on one surface; one 1.00 m outlier on 11-24, after a landing on something).
  // A model not measured yet: DAV's ground distance for it x 0.66 (the Excalibur's measured / DAV ratio), only a guess.
  private func RestKnown(m: ref<AVFModel>) -> Bool {
    return IsDefined(m) && m.index >= 0 && m.index < ArraySize(this.m_restBy) && this.m_restBy[m.index] > 0.0;
  }

  private func RestFor(m: ref<AVFModel>) -> Float {
    if this.RestKnown(m) {
      return this.m_restBy[m.index];
    };
    if !IsDefined(m) {
      return 0.66;
    };
    if Equals(m.key, "manticore") {
      return 1.5;
    };
    if Equals(m.key, "surveyor") {
      return 2.3;
    };
    if Equals(m.key, "valgus") || Equals(m.key, "mayhem") {
      return 0.53;
    };
    return 0.66;
  }

  // Build 20 (2026-11-28): "if there is some obstacle on the ground the AV will stop mid air before touching the
  // obstacle". While it comes down (under 12 m over its resting height), 10 times a second, 9 points under the hull:
  // RayAny from 0.15 m under the hull's lowest point (origin - resting height) down to the World Static ground at the
  // same point. A car, an NPC or a prop 0.35 m or more over that ground, or static ground 0.7 m over the ground under
  // the centre (a wall, a bench) = an obstacle. It then sinks no lower than 1 m over its top and waits there; the
  // caller looks for a clear spot after 6 s. Returns true while it holds over one.
  private func ObstacleClear() -> Void {
    this.m_obOn = false;
    this.m_obHoldT = 0.0;
    this.m_obNotified = false;
    this.m_obT = 0.0;
  }

  private func ProbeObstacle(veh: ref<VehicleObject>, m: ref<AVFModel>, rest: Float) -> Void {
    let p: Vector4 = veh.GetWorldPosition();
    let fw: Vector4 = veh.GetWorldForward();
    let fl: Float = MaxF(SqrtF(fw.X * fw.X + fw.Y * fw.Y), 0.05);
    let fx: Float = fw.X / fl;
    let fy: Float = fw.Y / fl;
    let rx: Float = fy;
    let ry: Float = -fx;
    let zs: Float = p.Z - rest - 0.15;
    let gc: Float = this.m_flight.aglValid ? this.m_flight.groundZ : zs - 30.0;
    let top: Float = -100000.0;
    let selfHits: Int32 = 0;
    let i: Int32 = 0;
    while i < 9 {
      let a: Int32 = i / 3;
      let b: Int32 = i % 3;
      let lf: Float = a == 0 ? m.length * 0.4 : (a == 1 ? 0.0 : -this.RearExt(m) * 0.8);
      let lr: Float = Cast<Float>(b - 1) * m.width * 0.4;
      let x: Float = p.X + rx * lr + fx * lf;
      let y: Float = p.Y + ry * lr + fy * lf;
      let st: TraceResult;
      let sz: Float = gc;
      if this.Ray(new Vector4(x, y, zs, 1.0), new Vector4(x, y, zs - 40.0, 1.0), st) {
        sz = st.position.Z;
      };
      if sz - gc >= 0.7 {
        top = MaxF(top, sz);   // static, much higher than the ground under the centre
      };
      let an: TraceResult;
      if this.RayAny(new Vector4(x, y, zs, 1.0), new Vector4(x, y, sz - 0.05, 1.0), an) {
        if zs - an.position.Z < 0.03 {
          selfHits += 1;   // started inside something: the hull itself (resting height guessed too low)
        } else {
          if an.position.Z - sz >= 0.35 {
            top = MaxF(top, an.position.Z);
          };
        };
      };
      i += 1;
    };
    let was: Bool = this.m_obOn;
    this.m_obOn = top > -1000.0;
    if this.m_obOn {
      this.m_obTop = top;
    };
    if NotEquals(this.m_obOn, was) {
      this.LogAlways(this.m_obOn ? "obstacle under the hull: top " + FloatToStringPrec(top - gc, 2) + " m over the ground, hull bottom " + FloatToStringPrec(p.Z - rest - gc, 2) + " m over it" : "obstacle gone");
    };
    if selfHits > 0 && !this.m_obSelfLogged {
      this.m_obSelfLogged = true;
      this.LogAlways("obstacle probe: " + IntToString(selfHits) + " of 9 rays started inside something (resting height " + FloatToStringPrec(rest, 2) + " m may be too low for this model)");
    };
  }

  private func ObstacleGuard(dt: Float, veh: ref<VehicleObject>, m: ref<AVFModel>, rest: Float, h: Float, cmd: ref<AVFCmd>, pilot: Bool) -> Bool {
    let sinking: Bool = !cmd.holdAlt && cmd.vz < 0.0;
    if !sinking || h > 12.0 || h < 0.4 {
      this.ObstacleClear();
      return false;
    };
    this.m_obT -= dt;
    if this.m_obT <= 0.0 {
      this.m_obT = 0.1;
      this.ProbeObstacle(veh, m, rest);
    };
    if !this.m_obOn {
      this.m_obHoldT = 0.0;
      return false;
    };
    let clear: Float = veh.GetWorldPosition().Z - rest - this.m_obTop;
    // no lower than 1 m over its top, slowing down on the way (0.8 m/s per metre of clearance)
    cmd.vz = MaxF(cmd.vz, ClampF(0.8 * (1.0 - clear), -3.0, 1.5));
    let holding: Bool = clear < 1.6;
    if holding {
      this.m_obHoldT += dt;
      if !this.m_obNotified {
        this.m_obNotified = true;
        let tall: String = FloatToStringPrec(MaxF(this.m_obTop - this.m_flight.groundZ, 0.0), 1);
        this.m_hud.Message(pilot ? "Obstacle under the hull (" + tall + " m): move off it to land." : "Something is in the way under your " + m.name + " (" + tall + " m): it waits 1 m above it.", 5.0);
      };
    };
    return holding;
  }

  // Build 19: V stands under the hull (its real outline + margin), below it and less than 15 m down.
  private func VUnderHull(veh: ref<VehicleObject>, m: ref<AVFModel>, margin: Float) -> Bool {
    let p: ref<PlayerPuppet> = this.Player();
    if !IsDefined(p) || !IsDefined(veh) || !IsDefined(m) {
      return false;
    };
    let pp: Vector4 = p.GetWorldPosition();
    let vp: Vector4 = veh.GetWorldPosition();
    if pp.Z >= vp.Z || vp.Z - pp.Z > 15.0 {
      return false;
    };
    let fw: Vector4 = veh.GetWorldForward();
    let fl: Float = MaxF(SqrtF(fw.X * fw.X + fw.Y * fw.Y), 0.05);
    let fx: Float = fw.X / fl;
    let fy: Float = fw.Y / fl;
    let dx: Float = pp.X - vp.X;
    let dy: Float = pp.Y - vp.Y;
    let lf: Float = dx * fx + dy * fy;
    let lr: Float = dx * fy - dy * fx;
    return lf < m.length * 0.5 + margin && lf > -(this.RearExt(m) + margin) && AbsF(lr) < m.width * 0.5 + margin;
  }

  // Build 19: angle from the hull's heading to the wanted heading h (rad, positive = turn right).
  private func HeadingErr(veh: ref<VehicleObject>, h: Vector4) -> Float {
    if AbsF(h.X) + AbsF(h.Y) < 0.01 {
      return 0.0;
    };
    let fw: Vector4 = veh.GetWorldForward();
    let fl: Float = MaxF(SqrtF(fw.X * fw.X + fw.Y * fw.Y), 0.05);
    let fx: Float = fw.X / fl;
    let fy: Float = fw.Y / fl;
    return AtanF(h.X * fy - h.Y * fx, h.X * fx + h.Y * fy);
  }

  // Touchdown. Build 20 (2026-11-28, design goal: "still coming a bit too close to the ground which makes it twitch"): while
  // the flight controller holds the hull, the game's wheel springs are off (Flight.Engage), so build 19's "sink until
  // the hull stops" let it sink below the height its springs carry it at; at the hand-back the springs came on and
  // pushed it up = the twitch. Now, for a model whose resting height is measured (RestKnown), it is handed back AT
  // that height (4 cm over it), sinking at 0.3 m/s, and the springs take it from there. Fallbacks: the gear stopped
  // it higher up (hull not 1 cm lower for 0.12 s with a descent asked for 0.4 s), or 0.15 m under the resting
  // height. A model not measured yet only has the contact test (and its resting height is measured after it).
  private func ResetTouchdown() -> Void {
    this.m_tdWhy = 0;
    this.m_tdOn = false;
    this.m_tdStall = 0.0;
    this.m_tdSteady = 0.0;
  }

  private func Touchdown(dt: Float, vzCmd: Float, h: Float, z: Float, known: Bool) -> Bool {
    // 3 m, like the old blocked test: the resting height of a model not measured yet is only a guess
    if vzCmd > -0.15 || h > 3.0 {
      this.ResetTouchdown();
      return false;
    };
    this.m_tdSteady += dt;
    if known && h <= 0.04 {
      this.m_tdWhy = 1;
      return true;
    };
    if h < -0.15 && this.m_tdSteady >= 0.2 {
      this.m_tdWhy = 2;
      return true;
    };
    // build 24: contact = the hull stands still although a descent is asked. Build 19's test ("not 1 cm lower for
    // 0.12 s") also counted a hull that paused or rose, and fired in the air (11-29 14:31: 1.40, 2.26, 2.45 and
    // 0.56 m over the resting height, the hull fell the rest). Now: within 2 cm, up or down, for 0.3 s close to the
    // resting height and 0.6 s higher up (standing on something).
    if !this.m_tdOn || AbsF(z - this.m_tdRef) > 0.02 {
      this.m_tdOn = true;
      this.m_tdRef = z;
      this.m_tdStall = 0.0;
      return false;
    };
    this.m_tdStall += dt;
    if this.m_tdSteady >= 0.4 && this.m_tdStall >= (h < 0.35 ? 0.3 : 0.6) {
      this.m_tdWhy = 3;
      return true;
    };
    return false;
  }

  // Build 25, TEMPORARY: what the hull does on the last 4 m of a landing, 10 lines a second: height over the resting
  // height, the position's Z, the sink rate the flight DLL reports, the rate asked for, how long the contact test has
  // seen it stand still, the DLL's ground flag, the engine.
  private func TdTrace(dt: Float, tag: String, veh: ref<VehicleObject>, h: Float, vzCmd: Float, hold: Bool) -> Void {
    if h > 4.0 {
      this.m_tdTraceT = 0.0;
      return;
    };
    this.m_tdTraceT -= dt;
    if this.m_tdTraceT > 0.0 {
      return;
    };
    this.m_tdTraceT = 0.1;
    let gnd: Bool = this.m_flight.IsOnGround();
    this.LogAlways("td " + tag + " h=" + FloatToStringPrec(h, 2) + " z=" + FloatToStringPrec(veh.GetWorldPosition().Z, 2) + " vz=" + FloatToStringPrec(this.m_flight.vzNow, 2) + " asked=" + (hold ? "hold" : FloatToStringPrec(vzCmd, 2)) + " still=" + FloatToStringPrec(this.m_tdStall, 2) + " gnd=" + ToString(gnd) + " eng=" + ToString(veh.IsEngineTurnedOn()));
  }

  // ... and for 3 s after the hand-back to game physics: where the hull goes from there
  private func TdAfter(dt: Float) -> Void {
    if this.m_tdAfterT <= 0.0 {
      return;
    };
    this.m_tdAfterT -= dt;
    this.m_tdAfterLogT -= dt;
    if this.m_tdAfterLogT > 0.0 {
      return;
    };
    this.m_tdAfterLogT = 0.2;
    let veh: ref<VehicleObject> = this.AV();
    if !IsDefined(veh) || !this.m_flight.bound || this.m_flight.engaged || !Equals(this.m_flight.vehID, this.m_avID) {
      this.m_tdAfterT = 0.0;
      return;
    };
    this.m_flight.UpdateAGL(0.0, true);
    this.LogAlways("td after " + FloatToStringPrec(3.0 - this.m_tdAfterT, 1) + " s: " + (this.m_flight.aglValid ? FloatToStringPrec(this.m_flight.agl, 2) : "?") + " m over the ground, z=" + FloatToStringPrec(veh.GetWorldPosition().Z, 2) + " eng=" + ToString(veh.IsEngineTurnedOn()));
  }

  private func TdWhy() -> String {
    if this.m_tdWhy == 1 {
      return "at the resting height";
    };
    if this.m_tdWhy == 2 {
      return "below the resting height";
    };
    return "contact, stood still " + FloatToStringPrec(this.m_tdStall, 2) + " s";
  }

  // Build 19 (2026-11-28): the front-left door (every charter model has it; DAV opened it the same way) opens when
  // V walks up to the aircraft and closes when V walks off; take-off and every unmanned flight close it.
  private func DoorState(veh: ref<VehicleObject>) -> VehicleDoorState {
    let ps: ref<VehicleComponentPS> = veh.GetVehiclePS();
    if !IsDefined(ps) {
      return VehicleDoorState.Closed;
    };
    return ps.GetDoorState(EVehicleDoor.seat_front_left);
  }

  private func SendDoor(veh: ref<VehicleObject>, open: Bool) -> Void {
    let ps: ref<VehicleComponentPS> = veh.GetVehiclePS();
    if !IsDefined(ps) {
      return;
    };
    if open {
      let evo: ref<VehicleDoorOpen> = new VehicleDoorOpen();
      evo.slotID = n"seat_front_left";
      evo.shouldAutoClose = false;
      evo.forceScene = false;
      GameInstance.GetPersistencySystem(this.m_gi).QueuePSEvent(ps.GetID(), ps.GetClassName(), evo);
    } else {
      let evc: ref<VehicleDoorClose> = new VehicleDoorClose();
      evc.slotID = n"seat_front_left";
      evc.forceScene = false;
      GameInstance.GetPersistencySystem(this.m_gi).QueuePSEvent(ps.GetID(), ps.GetClassName(), evc);
    };
    this.LogAlways("door " + (open ? "opened" : "closed"));
  }

  private func CloseDoor(veh: ref<VehicleObject>) -> Void {
    if IsDefined(veh) && Equals(this.DoorState(veh), VehicleDoorState.Open) {
      this.SendDoor(veh, false);
    };
  }

  private func TickDoor(dt: Float, veh: ref<VehicleObject>, p: ref<PlayerPuppet>) -> Void {
    this.m_doorT -= dt;
    if this.m_doorT > 0.0 {
      return;
    };
    this.m_doorT = 0.25;
    if this.m_hoverOn || this.m_flight.engaged && Equals(this.m_flight.vehID, veh.GetEntityID()) {
      return;   // flying (held in the air or coming to V)
    };
    let e: Vector4 = this.LocalToWorld(veh, this.m_model.entry);
    let pp: Vector4 = p.GetWorldPosition();
    let d: Float = this.HDist(e, pp);
    let dz: Float = AbsF(e.Z - pp.Z);
    let st: VehicleDoorState = this.DoorState(veh);
    // build 23, TEMPORARY (2026-11-29, design goal: "the door is not opening automatically (its inconsistent)"): the door state
    // the game reports and whether V is in range, one line per change
    let near: Bool = d <= this.m_model.entryRadius + 2.5 && dz < 3.5;
    let code: Int32 = EnumInt(st) * 2 + (near ? 1 : 0);
    if code != this.m_doorTrace {
      this.m_doorTrace = code;
      this.LogAlways("door trace: state " + IntToString(EnumInt(st)) + ", V " + FloatToStringPrec(d, 1) + " m from the entry (opens within " + FloatToStringPrec(this.m_model.entryRadius + 2.5, 1) + "), " + FloatToStringPrec(dz, 1) + " m level difference");
    };
    if d <= this.m_model.entryRadius + 2.5 && dz < 3.5 {
      if Equals(st, VehicleDoorState.Closed) {
        this.SendDoor(veh, true);
        this.m_doorT = 1.0;
      };
    } else {
      if (d > this.m_model.entryRadius + 4.0 || dz > 4.5) && Equals(st, VehicleDoorState.Open) {
        this.SendDoor(veh, false);
        this.m_doorT = 1.0;
      };
    };
  }

  private func TrySpawn() -> Void {
    this.EnsureRadio();
    let m: ref<AVFModel> = this.m_model;
    let spot: Vector4;
    let spotFwd: Vector4;
    if !this.FindSpot(m, spot, spotFwd) {
      if !this.m_noSpotNotified {
        this.m_hud.Message("Your " + m.name + " has no open landing zone near you. Get to open ground (hold " + this.CallKeyName() + " to cancel).", 6.0);
        this.m_noSpotNotified = true;
        this.Log("no landing spot near V");
      };
      this.m_retryAt = this.Now() + 4.0;
      return;
    };
    this.m_spot = spot;
    this.m_spotFwd = spotFwd;   // build 19: the heading it lands with (door side towards V)
    this.ResetTouchdown();
    // fly in from the depot side on a clear line, or come straight down from above
    let dx: Float = this.m_depot.X - spot.X;
    let dy: Float = this.m_depot.Y - spot.Y;
    let dl: Float = MaxF(SqrtF(dx * dx + dy * dy), 1.0);
    let base: Float = AtanF(dy / dl, dx / dl);
    let target: Vector4 = new Vector4(spot.X, spot.Y, spot.Z + 35.0, 1.0);
    let start: Vector4;
    let found: Bool = false;
    let tries: array<Float>;
    ArrayPush(tries, 0.0);
    ArrayPush(tries, 1.047);
    ArrayPush(tries, -1.047);
    ArrayPush(tries, 2.094);
    ArrayPush(tries, -2.094);
    let heights: array<Float>;
    ArrayPush(heights, 80.0);
    ArrayPush(heights, 120.0);
    ArrayPush(heights, 160.0);
    for t in tries {
      if found {
        break;
      };
      for h in heights {
        let s: Vector4 = new Vector4(spot.X + 180.0 * CosF(base + t), spot.Y + 180.0 * SinF(base + t), spot.Z + h, 1.0);
        let hit: TraceResult;
        if !this.Ray(s, target, hit) {
          start = s;
          found = true;
          break;
        };
      };
    };
    if found {
      this.m_phase = 0;
    } else {
      start = new Vector4(spot.X, spot.Y, spot.Z + 100.0, 1.0);
      this.m_phase = 1;
    };
    this.m_approach = target;
    this.m_glideZ0 = start.Z;
    this.m_glideD0 = MaxF(this.HDist(start, target), 1.0);
    let dir: Vector4 = new Vector4(target.X - start.X, target.Y - start.Y, 0.0, 0.0);
    if AbsF(dir.X) + AbsF(dir.Y) < 0.1 {
      dir = new Vector4(-dx, -dy, 0.0, 0.0);
    };
    let spec: ref<DynamicEntitySpec> = new DynamicEntitySpec();
    spec.recordID = m.record;
    spec.appearanceName = AVFParts.Livery(m.key, this.m_settings, m.appearance);
    spec.position = start;
    spec.orientation = EulerAngles.ToQuat(Vector4.ToRotation(dir));
    spec.persistState = false;
    spec.persistSpawn = false;
    spec.alwaysSpawned = true;
    ArrayPush(spec.tags, n"CyberslopAVFlight");
    this.m_avID = GameInstance.GetDynamicEntitySystem().CreateEntity(spec);
    this.m_state = AVFState.Arriving;
    this.m_phaseT = 0.0;
    this.m_spawnWait = 0.0;
    this.m_hud.Message("Your " + m.name + " is on final approach.", 4.0);
    this.Log("spawned " + m.name + (found ? " for a glide-in" : " for a vertical descent") + ", spot " + FloatToStringPrec(this.HDist(spot, this.Player().GetWorldPosition()), 0) + " m from V");
  }

  private func SendAway(why: String) -> Void {
    let veh: ref<VehicleObject> = this.AV();
    // build 22: followers aboard get out first (TickCrew, over a few ticks, or once V has landed after an air
    // exit); TickCrew then calls SendAway again. Scalars only here: the call key runs outside the tick chain.
    if this.m_crewState != 0 {
      if !this.m_crewAfter {
        this.m_crewAfterAbandoned = Equals(why, "abandoned");
        this.m_crewAfter = true;
        if this.m_crewState == 1 {
          this.CrewAsk(1, 3);
        };
        this.m_hud.Message("Your followers get out first.", 3.0);
        this.Log("send-away waits for the followers (crew state " + IntToString(this.m_crewState) + ")");
      };
      return;
    };
    this.SettleBill(why);
    // no fly-out while the flight DLL is busy keeping the Night Hunter in the air (piloted or left hovering)
    if !IsDefined(veh) || IsDefined(this.m_pilotVeh) && this.m_isNH && this.m_airborne || this.m_hoverOn && this.m_hoverNH {
      this.Despawn();
      return;
    };
    this.EndHover(false, "sent away");   // a charter left hovering departs from where it is
    this.CloseDoor(veh);                 // build 19
    let pp: Vector4 = this.Player().GetWorldPosition();
    let vp: Vector4 = veh.GetWorldPosition();
    let dx: Float = this.m_depot.X - vp.X;
    let dy: Float = this.m_depot.Y - vp.Y;
    let dl: Float = SqrtF(dx * dx + dy * dy);
    if dl < 1.0 {
      dx = vp.X - pp.X;
      dy = vp.Y - pp.Y;
      dl = MaxF(SqrtF(dx * dx + dy * dy), 1.0);
    };
    this.m_departDir = new Vector4(dx / dl, dy / dl, 0.0, 0.0);
    this.m_state = AVFState.Departing;
    this.m_phase = 10;
    this.m_phaseT = 0.0;
    this.m_departTopZ = this.DepartTopAhead(vp, 500.0);
    this.m_departScanT = 0.0;
    this.m_departBlocked = false;
    this.m_departBlockedT = 0.0;
    this.Log("departure: tallest known column on the way out " + (this.m_departTopZ >= 0.0 ? FloatToStringPrec(this.m_departTopZ, 0) + " m, climbing to " + FloatToStringPrec(this.m_departTopZ + 25.0, 0) + " m" : "unknown, climbing to 60 m over the ground") + " (now " + FloatToStringPrec(vp.Z, 0) + " m)");
    if !this.m_flight.Bind(veh, this.m_model) {
      this.Despawn();
      return;
    };
    veh.TurnEngineOn(true);
    this.m_flight.Engage();
    this.Log("departing (" + why + ")");
  }

  // build 16: the reason (abandoned) goes in front of the bill, in one message
  private func SettleBill(why: String) -> Void {
    let pre: String = this.m_billPrefix;
    this.m_billPrefix = "";
    let text: String = this.SettleBillText(why);
    if StrLen(pre) > 0 || StrLen(text) > 0 {
      this.m_hud.Message(pre + text, StrLen(text) > 20 ? 7.0 : 5.0);
    };
  }

  // the bill as text ("" = nothing was open); charges the wallet
  private func SettleBillText(why: String) -> String {
    if !this.p_open {
      return "";
    };
    let due: Int32 = this.MeterCost();
    this.p_open = false;
    this.p_due = 0;
    let rentMin: Int32 = RoundF(this.m_rentS / 60.0);
    if due <= 0 {
      return "Charter closed.";
    };
    let paid: Int32 = this.TakeMoney(due, "AV charter " + this.m_model.name + " (flight)");
    let msg: String = "Charter settled: " + AVFSystem.Eddies(paid) + " eb (" + IntToString(rentMin) + " min, " + IntToString(RoundF(this.m_fuelL)) + " L fuel)";
    if paid < due {
      msg += ". " + AVFSystem.Eddies(due - paid) + " eb unpaid.";
    };
    this.Log("bill " + why + ": " + IntToString(paid) + " / " + IntToString(due) + " eb, " + FloatToStringPrec(this.m_rentS, 0) + " s, " + FloatToStringPrec(this.m_fuelL, 1) + " L");
    return msg;
  }

  private func MeterCost() -> Int32 {
    if !IsDefined(this.m_model) {
      return 0;
    };
    let rent: Float = this.m_rentS / 3600.0 * this.m_model.rentPerHour * this.m_settings.priceScale;
    return RoundF(rent + this.m_fuelL * this.m_settings.fuelPrice);
  }

  private func Despawn() -> Void {
    // build 22: anyone still aboard is taken out and stood near V by TickCrew (the tick keeps running for it)
    this.CrewAsk(1, 6);
    this.m_crewAfter = false;
    if this.m_hoverOn && !this.m_hoverNH {
      this.EndHover(false, "the charter is gone");
    };
    if this.m_flight.bound && Equals(this.m_flight.vehID, this.m_avID) {
      this.m_flight.Release();
    };
    if EntityID.IsDefined(this.m_avID) {
      GameInstance.GetDynamicEntitySystem().DeleteEntity(this.m_avID);
    };
    this.m_avID = new EntityID();
    this.m_state = AVFState.None;
    this.m_hud.Hide();
    this.Log("despawned");
  }

  private func DisableDoors(veh: ref<VehicleObject>) -> Void {
    let ps: ref<VehicleComponentPS> = veh.GetVehiclePS();
    if !IsDefined(ps) {
      return;
    };
    let i: Int32 = 0;
    while i < 6 {
      let evt: ref<VehicleDoorInteractionStateChange> = new VehicleDoorInteractionStateChange();
      evt.source = "CyberslopAVFlight";
      evt.door = IntEnum<EVehicleDoor>(i);
      evt.newState = VehicleDoorInteractionState.Disabled;
      GameInstance.GetPersistencySystem(this.m_gi).QueuePSEvent(ps.GetID(), ps.GetClassName(), evt);
      i += 1;
    };
  }

  // ---------------------------------------------------------------- boarding / mounting

  public func OnBoardPressed() -> Void {
    if NotEquals(this.m_state, AVFState.Parked) || this.PlayerInVehicle() {
      return;
    };
    let veh: ref<VehicleObject> = this.AV();
    let p: ref<PlayerPuppet> = this.Player();
    if !IsDefined(veh) || !IsDefined(p) || !this.NearEntry(veh, p) {
      return;
    };
    let seat: CName = this.ChosenSeat(this.m_model);
    let mountData: ref<MountEventData> = new MountEventData();
    mountData.isInstant = false;
    mountData.slotName = seat;
    mountData.mountParentEntityId = veh.GetEntityID();
    let slot: MountingSlotId;
    slot.id = seat;
    let info: MountingInfo;
    info.childId = p.GetEntityID();
    info.parentId = veh.GetEntityID();
    info.slotId = slot;
    let req: ref<MountingRequest> = new MountingRequest();
    req.lowLevelMountingInfo = info;
    req.mountData = mountData;
    GameInstance.GetMountingFacility(this.m_gi).Mount(req);
    this.Log("board " + NameToString(seat));
  }

  // Build 18: the seat from Mod Settings (2026-11-26, design goal: "always sits in the back right seat"). The flight input is raw
  // (Codeware key / axis callbacks), so V flies from any seat. Seat lists from DAV's model table: every charter has
  // all four seats except the Atlus (front left, back left, back right): front right falls back to the pilot seat there.
  private func ChosenSeat(m: ref<AVFModel>) -> CName {
    let s: AVFSeat = IsDefined(this.m_settings) ? this.m_settings.seat : AVFSeat.BackRight;
    if Equals(s, AVFSeat.FrontRight) {
      if IsDefined(m) && Equals(m.key, "atlus") {
        return n"seat_front_left";
      };
      return n"seat_front_right";
    };
    if Equals(s, AVFSeat.BackLeft) {
      return n"seat_back_left";
    };
    if Equals(s, AVFSeat.BackRight) {
      return n"seat_back_right";
    };
    return n"seat_front_left";
  }

  private func NearEntry(veh: ref<VehicleObject>, p: ref<PlayerPuppet>) -> Bool {
    let e: Vector4 = this.LocalToWorld(veh, this.m_model.entry);
    let pp: Vector4 = p.GetWorldPosition();
    return this.HDist(e, pp) <= this.m_model.entryRadius + 0.5 && AbsF(e.Z - pp.Z) < 3.5;
  }

  public func OnPlayerMounted(veh: ref<VehicleObject>, slot: CName) -> Void {
    this.Log("diag mounted " + TDBID.ToStringDEBUG(veh.GetRecordID()) + " slot " + NameToString(slot));
    // build 18: the charter is flown from whatever seat V boarded (Mod Settings "Your seat"); any other vehicle
    // (the Night Hunter) only from the driver seat, as before
    let charter: Bool = EntityID.IsDefined(this.m_avID) && Equals(veh.GetEntityID(), this.m_avID);
    if !charter && !Equals(slot, n"seat_front_left") {
      return;
    };
    this.EnsureRadio();
    if charter {
      // right-hand seats get out on the right: the exit point is mirrored (DAV's exit points are the left side)
      this.m_seatRight = Equals(slot, n"seat_front_right") || Equals(slot, n"seat_back_right");
      this.m_isNH = false;
      this.m_pilotModel = this.m_model;
      this.m_state = AVFState.Piloting;
      this.m_awayT = 0.0;
      this.m_engineOffT = 1.5;   // the mount starts the engine; it stays off until take-off
      if !this.m_mileageDone {
        let cb: ref<AVFMileageCall> = new AVFMileageCall();
        cb.gi = this.m_gi;
        GameInstance.GetDelaySystem(this.m_gi).DelayCallback(cb, 2.0, false);
        this.m_mileageDone = true;
      };
      this.BeginPilot(veh);
      this.CrewAskBoard(slot);   // build 22: TickCrew seats the followers
      if this.m_flight.engaged && Equals(this.m_flight.vehID, veh.GetEntityID()) {
        // boarded while the controller still flies it (left hovering, or not through Board): take over in the air
        this.EndHover(false, "boarded");
        this.m_airborne = true;
        this.m_airT = 0.0;
        this.SetBlocked(true);
        this.ShowHintsFor(2);
      };
      return;
    };
    let nh: ref<AVFModel> = this.NightHunterModel();
    if IsDefined(nh) && veh.GetRecordID() == nh.record && !this.m_settings.flyNightHunter {
      // build 17: the Night Hunter keeps its own hover-tank controls unless the setting is on
      this.Log("Night Hunter: flight controls off (Mod Settings), left to the vehicle");
      return;
    };
    if IsDefined(nh) && veh.GetRecordID() == nh.record {
      this.m_isNH = true;
      this.m_pilotModel = nh;
      this.BeginPilot(veh);
      if this.m_hoverOn && Equals(this.m_hoverID, veh.GetEntityID()) && this.m_flight.engaged && Equals(this.m_flight.vehID, veh.GetEntityID()) {
        // boarded the Night Hunter that was left hovering: take over in the air (m_nhRest is still its own)
        this.EndHover(false, "boarded");
        this.m_airborne = true;
        this.m_airT = 0.0;
        this.SetBlocked(true);
        this.ShowHintsFor(2);
      };
    };
  }

  private func BeginPilot(veh: ref<VehicleObject>) -> Void {
    this.m_pilotVeh = veh;
    this.m_pilotID = veh.GetEntityID();
    this.m_exitDoorReq = false;
    this.m_exitDoorT = 0.0;
    this.m_doorAirT = 0.0;
    this.m_hadPilot = true;
    this.m_pilotT = 0.0;
    this.m_lostT = 0.0;
    this.m_airborne = false;
    this.m_takeoffT = 0.0;
    this.m_vSet = 0.0;
    this.m_steer = 0.0;
    this.m_lift = 0.0;
    this.m_volSent = -100.0;
    this.m_thrustSent = -1.0;
    this.m_input.StartPilot();
    this.ShowHintsFor(1);
    this.StartTick();
    this.Log("pilot seat: " + this.m_pilotModel.name);
    this.m_domeOn = false;
    this.m_domeT = (!this.m_isNH && this.m_settings.crystalDome && AVFParts.HasDome(this.m_pilotModel.key)) ? 3.0 : 0.0;
    this.m_apLatch = false;
    this.m_auto.Stop();
  }

  public func InCharterSeat() -> Bool {
    return IsDefined(this.m_pilotVeh) && !this.m_isNH;
  }

  // Build 24 (2026-11-29, design goal: "door should always open before exiting"): called by the exit state's start (Hooks.reds).
  // Only sets a field; TickPilot opens the door on the next tick. The aircraft's exit delay (avflight.yaml, 0.8-2.3 s)
  // runs after this before V leaves the seat.
  public func OnExitStart() -> Void {
    if this.InCharterSeat() {
      this.m_exitDoorReq = true;
    };
  }

  public func OnPlayerUnmounted(veh: ref<VehicleObject>) -> Void {
    let pv: ref<VehicleObject> = this.m_pilotVeh;
    if !IsDefined(pv) || !Equals(pv.GetEntityID(), veh.GetEntityID()) {
      return;
    };
    this.m_input.StopPilot();
    this.m_hadPilot = false;
    this.m_auto.Stop();
    this.m_domeT = 0.0;
    if this.m_domeOn {
      AVFParts.SetDome(this.m_gi, veh, false);
      this.m_domeOn = false;
    };
    let wasAirborne: Bool = this.m_airborne;
    let holds: Bool = false;
    if this.m_airborne {
      // only possible with "Allow getting out in the air" or a forced exit. V, 2026-11-23: the aircraft must stay
      // in the air, not drop: the controller keeps flying it unmanned, stops it and holds the position
      this.m_airborne = false;
      holds = this.StartHover(veh, this.m_pilotModel, this.m_isNH);
      if !holds {
        this.m_flight.Disengage();
      };
    };
    this.SetBlocked(false);
    this.m_pilotVeh = null;
    if this.m_isNH {
      if !holds && this.m_flight.bound && Equals(this.m_flight.vehID, veh.GetEntityID()) {
        this.m_flight.Release();
      };
      this.m_hud.Hide();
      if holds {
        this.m_hud.Message("The Night Hunter holds its position. Bring it to you: double tap " + this.KeyLabel(this.m_settings.keyCall) + ".", 5.0);
      };
      this.Log("left the Night Hunter" + (holds ? " in the air" : ""));
      return;
    };
    if Equals(this.m_state, AVFState.Piloting) {
      this.m_state = AVFState.Parked;
      // build 19: in the air too: the game's exit left V standing on the roof of the holding aircraft (2026-11-28),
      // now V is put beside the hull and falls from there (TickParked)
      this.m_exitTeleport = true;
      this.m_exitAir = wasAirborne;
      // build 24: the door opened for the exit; in the air nothing closes it (TickDoor is off while it flies): 4 s
      this.m_exitDoorReq = false;
      this.m_exitDoorT = 0.0;
      this.m_doorAirT = wasAirborne ? 4.0 : 0.0;
      this.m_restMeasureT = wasAirborne ? 0.0 : 1.5;
      this.m_awayT = 0.0;
      // build 21: followers get out with V on the ground; in the air they stay aboard until V has landed
      this.CrewAsk(wasAirborne ? 2 : 1, 1);   // build 22: only asks, TickCrew does it
      if holds {
        this.m_hud.Message("Your " + this.m_model.name + " holds its position. Bring it to you: double tap " + this.KeyLabel(this.m_settings.keyCall) + ". Send away: hold " + this.CallKeyName() + ".", 6.0);
      };
      this.Log("left the AV" + (wasAirborne ? (holds ? " in the air" : " in the air, no hover hold") : ""));
    };
  }

  // ---------------------------------------------------------------- followers aboard (build 21, reworked in build 22)
  // Build 22: the mount / unmount hooks, the input and Despawn only set scalar request fields (CrewAskBoard / CrewAsk);
  // every list write and every mount, unmount and teleport happens in TickCrew on the tick chain.

  // A follower of V: AI role Follower with V as its friendly / follow target (AMM companions, Salvage units, quest
  // followers), alive, not defeated, a human or an android (drones and mechs have no seat animations).
  private func IsFollower(npc: ref<NPCPuppet>) -> Bool {
    if !IsDefined(npc) || npc.IsDead() || ScriptedPuppet.IsDefeated(npc) || !ScriptedPuppet.IsActive(npc) {
      return false;
    };
    let t: gamedataNPCType = npc.GetNPCType();
    if NotEquals(t, gamedataNPCType.Human) && NotEquals(t, gamedataNPCType.Android) {
      return false;
    };
    let ai: ref<AIHumanComponent> = npc.GetAIControllerComponent();
    if !IsDefined(ai) {
      return false;
    };
    let role: ref<AIRole> = ai.GetAIRole();
    if !IsDefined(role) || NotEquals(role.GetRoleEnum(), EAIRole.Follower) {
      return false;
    };
    if ai.IsPlayerCompanion() {
      return true;
    };
    let fr: ref<AIFollowerRole> = role as AIFollowerRole;
    if IsDefined(fr) {
      let ft: wref<GameObject> = fr.GetFollowTarget();
      return IsDefined(ft) && ft.IsPlayer();
    };
    return false;
  }

  private func CrewIndex(id: EntityID) -> Int32 {
    let i: Int32 = 0;
    while i < ArraySize(this.m_crew) {
      if IsDefined(this.m_crew[i].npc) && Equals(this.m_crew[i].npc.GetEntityID(), id) {
        return i;
      };
      i += 1;
    };
    return -1;
  }

  private func CrewSeatTaken(seat: CName) -> Bool {
    let i: Int32 = 0;
    while i < ArraySize(this.m_crew) {
      if Equals(this.m_crew[i].seat, seat) {
        return true;
      };
      i += 1;
    };
    return false;
  }

  // Sitting in this vehicle (not just any vehicle)?
  private func SeatedIn(obj: ref<GameObject>, vid: EntityID) -> Bool {
    if !IsDefined(obj) || !VehicleComponent.IsMountedToVehicle(this.m_gi, obj) {
      return false;
    };
    let info: MountingInfo = GameInstance.GetMountingFacility(this.m_gi).GetMountingInfoSingleWithObjects(obj);
    return Equals(info.parentId, vid);
  }

  // From the mount hook: V sat down in the charter. Scalars only.
  private func CrewAskBoard(slot: CName) -> Void {
    this.m_crewAfter = false;   // boarding again cancels a send-away that was waiting for the followers
    this.m_crewBoardSlot = slot;
    this.m_crewBoardReq = true;
  }

  // From the unmount hook, the wreck check, a lost pilot seat and Despawn. kind 1 = out now, 2 = V got out in the
  // air (they stay aboard until V stands on the ground). Scalars only.
  private func CrewAsk(kind: Int32, why: Int32) -> Void {
    this.m_crewBoardReq = false;
    if this.m_crewState == 1 || (kind == 1 && this.m_crewState == 2) {
      this.m_crewWhy = why;
      this.m_crewExitReq = kind;
    };
  }

  private func CrewWhy() -> String {
    switch this.m_crewWhy {
      case 1:
        return "V got out";
      case 2:
        return "V is on the ground";
      case 3:
        return "the charter is sent away";
      case 4:
        return "the charter is destroyed";
      case 5:
        return "pilot seat lost";
      case 6:
        return "the charter is gone";
      case 7:
        return "20 s after V got out in the air";
    };
    return "?";
  }

  private func CancelCrewCmd(m: ref<AVFCrew>, mount: Bool) -> Void {
    if !IsDefined(m.npc) {
      return;
    };
    let ai: ref<AIHumanComponent> = m.npc.GetAIControllerComponent();
    if mount {
      if IsDefined(m.inCmd) && IsDefined(ai) {
        ai.CancelCommand(m.inCmd);
      };
      m.inCmd = null;
    } else {
      if IsDefined(m.outCmd) && IsDefined(ai) {
        ai.CancelCommand(m.outCmd);
      };
      m.outCmd = null;
    };
  }

  // V sits in the charter (vSlot): seat the followers near V in the free passenger seats. Runs from TickCrew.
  private func BoardCrew(veh: ref<VehicleObject>, vSlot: CName) -> Void {
    let p: ref<PlayerPuppet> = this.Player();
    if !IsDefined(this.m_settings) || !this.m_settings.bringFollowers || !IsDefined(p) || !IsDefined(veh) {
      return;
    };
    let vid: EntityID = veh.GetEntityID();
    let i: Int32;
    // V boarded again while they were still aboard or getting out: whoever still sits in the charter stays; the
    // dead, the despawned and those already outside are dropped (the scan below seats the ones near V again)
    i = ArraySize(this.m_crew) - 1;
    while i >= 0 {
      let m: ref<AVFCrew> = this.m_crew[i];
      this.CancelCrewCmd(m, false);
      if !IsDefined(m.npc) || m.npc.IsDead() || !this.SeatedIn(m.npc, vid) {
        this.CancelCrewCmd(m, true);
        ArrayErase(this.m_crew, i);
      };
      i -= 1;
    };
    let seats: array<CName>;
    ArrayPush(seats, n"seat_front_right");
    ArrayPush(seats, n"seat_back_left");
    ArrayPush(seats, n"seat_back_right");
    let free: array<CName>;
    i = 0;
    while i < ArraySize(seats) {
      let s: CName = seats[i];
      if !Equals(s, vSlot) && !this.CrewSeatTaken(s) && VehicleComponent.HasSlot(this.m_gi, veh, s) && !VehicleComponent.IsSlotOccupied(this.m_gi, vid, s) {
        ArrayPush(free, s);
      };
      i += 1;
    };
    let npcs: array<ref<NPCPuppet>> = p.GetNPCsAroundObject(20.0);
    let added: Int32 = 0;
    let left: Int32 = 0;
    i = 0;
    while i < ArraySize(npcs) {
      let npc: ref<NPCPuppet> = npcs[i];
      if this.IsFollower(npc) && this.CrewIndex(npc.GetEntityID()) < 0 {
        if VehicleComponent.IsMountedToVehicle(this.m_gi, npc) {
          if this.SeatedIn(npc, vid) {
            // already in the charter (seated by another mod, or left over): tracked from now on, so it gets out with V
            let info: MountingInfo = GameInstance.GetMountingFacility(this.m_gi).GetMountingInfoSingleWithObjects(npc);
            let am: ref<AVFCrew> = new AVFCrew();
            am.npc = npc;
            am.seat = info.slotId.id;
            ArrayPush(this.m_crew, am);
            this.LogAlways("crew: " + TDBID.ToStringDEBUG(npc.GetRecordID()) + " already in " + NameToString(am.seat) + ", tracked");
          };
        } else {
          if ArraySize(free) > 0 {
            let nm: ref<AVFCrew> = new AVFCrew();
            nm.npc = npc;
            nm.seat = free[0];
            ArrayErase(free, 0);
            this.MountCrew(nm, veh, false);
            ArrayPush(this.m_crew, nm);
            added += 1;
            this.LogAlways("crew: " + TDBID.ToStringDEBUG(npc.GetRecordID()) + " -> " + NameToString(nm.seat));
          } else {
            left += 1;
          };
        };
      };
      i += 1;
    };
    if ArraySize(this.m_crew) > 0 {
      this.m_crewState = 1;
      this.m_crewT = 0.0;
      this.m_crewCheck = added > 0;
    } else {
      this.m_crewState = 0;
      this.m_crewCheck = false;
    };
    if added > 0 || left > 0 {
      let msg: String = "";
      if added == 1 {
        msg = "1 follower boards with you.";
      };
      if added > 1 {
        msg = IntToString(added) + " followers board with you.";
      };
      if left > 0 {
        msg += (added > 0 ? " " : "") + (left == 1 ? "1 follower stays behind: no free seat." : IntToString(left) + " followers stay behind: no free seat.");
      };
      this.m_hud.Message(msg, 4.0);
      this.LogAlways("crew: " + IntToString(added) + " seated, " + IntToString(left) + " left behind (no seat), " + IntToString(ArraySize(this.m_crew)) + " aboard, V in " + NameToString(vSlot));
    };
  }

  // lowLevel = false: AI mount command (the AI knows it sits there); true: the mounting facility directly (fallback)
  private func MountCrew(m: ref<AVFCrew>, veh: ref<VehicleObject>, lowLevel: Bool) -> Void {
    let md: ref<MountEventData> = new MountEventData();
    md.slotName = m.seat;
    md.mountParentEntityId = veh.GetEntityID();
    md.isInstant = true;
    md.ignoreHLS = true;
    if lowLevel {
      let slot: MountingSlotId;
      slot.id = m.seat;
      let info: MountingInfo;
      info.childId = m.npc.GetEntityID();
      info.parentId = veh.GetEntityID();
      info.slotId = slot;
      let req: ref<MountingRequest> = new MountingRequest();
      req.lowLevelMountingInfo = info;
      req.mountData = md;
      GameInstance.GetMountingFacility(this.m_gi).Mount(req);
      return;
    };
    let cmd: ref<AIMountCommand> = new AIMountCommand();
    cmd.mountData = md;
    m.inCmd = cmd;
    m.npc.GetAIControllerComponent().SendCommand(cmd);
  }

  private func UnmountCrew(m: ref<AVFCrew>, veh: ref<VehicleObject>) -> Void {
    if !VehicleComponent.IsMountedToVehicle(this.m_gi, m.npc) {
      return;
    };
    let ai: ref<AIHumanComponent> = m.npc.GetAIControllerComponent();
    if !IsDefined(ai) {
      return;
    };
    let md: ref<MountEventData> = new MountEventData();
    md.slotName = m.seat;
    md.isInstant = true;
    md.ignoreHLS = true;
    if IsDefined(veh) {
      md.mountParentEntityId = veh.GetEntityID();
    };
    let cmd: ref<AIUnmountCommand> = new AIUnmountCommand();
    cmd.mountData = md;
    m.outCmd = cmd;
    ai.SendCommand(cmd);
  }

  // The mounting facility directly, for anyone the AI command did not get out.
  private func ForceOut(npc: ref<ScriptedPuppet>) -> Void {
    let info: MountingInfo = GameInstance.GetMountingFacility(this.m_gi).GetMountingInfoSingleWithObjects(npc);
    let un: ref<UnmountingRequest> = new UnmountingRequest();
    un.lowLevelMountingInfo = info;
    let md: ref<MountEventData> = new MountEventData();
    md.isInstant = true;
    un.mountData = md;
    GameInstance.GetMountingFacility(this.m_gi).Unmount(un);
  }

  // Step 1 of getting out: a boarding order still pending is cancelled, the AI is told to get out. TickCrew does
  // the rest: low-level unmount at 0.5 s for anyone still seated, then the teleport once V stands outside.
  private func CrewOut() -> Void {
    if ArraySize(this.m_crew) == 0 {
      this.m_crewState = 0;
      return;
    };
    let veh: ref<VehicleObject> = this.AV();
    let i: Int32 = 0;
    while i < ArraySize(this.m_crew) {
      let m: ref<AVFCrew> = this.m_crew[i];
      if IsDefined(m.npc) {
        this.CancelCrewCmd(m, true);
        this.UnmountCrew(m, veh);
      };
      i += 1;
    };
    this.m_crewState = 3;
    this.m_crewT = 0.0;
    this.m_crewReadyT = 0.0;
    this.m_crewForced = false;
    this.m_crewCheck = false;
    this.LogAlways("crew: getting out (" + this.CrewWhy() + ")");
  }

  // A place to stand at c: not on another follower's spot, not inside or under the charter, ground under it near
  // V's level, and (los) nothing between V and it. spot = c on that ground.
  private func CrewSpotOk(from: Vector4, c: Vector4, veh: ref<VehicleObject>, los: Bool, used: array<Vector4>, out spot: Vector4) -> Bool {
    let i: Int32 = 0;
    while i < ArraySize(used) {
      if this.HDist(used[i], c) < 0.9 {
        return false;
      };
      i += 1;
    };
    if IsDefined(veh) && IsDefined(this.m_model) {
      let vp: Vector4 = veh.GetWorldPosition();
      if AbsF(vp.Z - from.Z) < this.m_model.height + 3.0 {
        let vf: Vector4 = veh.GetWorldForward();
        let vr: Vector4 = veh.GetWorldRight();
        let dx: Float = c.X - vp.X;
        let dy: Float = c.Y - vp.Y;
        let lx: Float = dx * vr.X + dy * vr.Y;
        let ly: Float = dx * vf.X + dy * vf.Y;
        if AbsF(lx) < this.m_model.width * 0.5 + 0.6 && AbsF(ly) < this.m_model.length * 0.5 + 0.6 {
          return false;
        };
      };
    };
    let hit: TraceResult;
    if !this.RayAny(new Vector4(c.X, c.Y, from.Z + 1.2, 1.0), new Vector4(c.X, c.Y, from.Z - 1.5, 1.0), hit) {
      return false;
    };
    if hit.normal.Z < 0.7 {
      return false;
    };
    let gz: Float = hit.position.Z;
    if los {
      let h2: TraceResult;
      if this.RayAny(new Vector4(from.X, from.Y, from.Z + 1.0, 1.0), new Vector4(c.X, c.Y, gz + 1.0, 1.0), h2) {
        return false;
      };
    };
    spot = new Vector4(c.X, c.Y, gz + 0.05, 1.0);
    return true;
  }

  // Step 2 of getting out: stand the crew near V. Tried in this order, each spot checked by CrewSpotOk: a row
  // 1.6 m behind V, beside V, in front, then rings of 3.5 m and 5.5 m around V. vInside (V still sits in the
  // charter, only after a wreck or a timeout): no line-of-sight test, the hull would block every spot.
  private func PlaceCrew(vInside: Bool) -> Void {
    let p: ref<PlayerPuppet> = this.Player();
    let n: Int32 = ArraySize(this.m_crew);
    if IsDefined(p) && n > 0 {
      let pos: Vector4 = p.GetWorldPosition();
      let fwd: Vector4 = p.GetWorldForward();
      fwd.Z = 0.0;
      fwd = Vector4.Normalize(fwd);
      let right: Vector4 = new Vector4(fwd.Y, -fwd.X, 0.0, 0.0);
      let face: EulerAngles = p.GetWorldOrientation().ToEulerAngles();
      let veh: ref<VehicleObject> = this.AV();
      // offsets from V: X = to the right, Y = forward
      let cand: array<Vector4>;
      let j: Int32 = 0;
      while j < n {
        ArrayPush(cand, new Vector4((Cast<Float>(j) - Cast<Float>(n - 1) * 0.5) * 1.3, -1.6, 0.0, 0.0));
        j += 1;
      };
      ArrayPush(cand, new Vector4(1.4, 0.0, 0.0, 0.0));
      ArrayPush(cand, new Vector4(-1.4, 0.0, 0.0, 0.0));
      ArrayPush(cand, new Vector4(2.7, 0.0, 0.0, 0.0));
      ArrayPush(cand, new Vector4(-2.7, 0.0, 0.0, 0.0));
      ArrayPush(cand, new Vector4(1.4, 1.6, 0.0, 0.0));
      ArrayPush(cand, new Vector4(-1.4, 1.6, 0.0, 0.0));
      ArrayPush(cand, new Vector4(0.0, 2.4, 0.0, 0.0));
      j = 0;
      while j < 16 {
        let r: Float = j < 8 ? 3.5 : 5.5;
        let a: Float = Cast<Float>(j % 8) * 0.7854;
        ArrayPush(cand, new Vector4(r * SinF(a), -r * CosF(a), 0.0, 0.0));
        j += 1;
      };
      let used: array<Vector4>;
      let placed: Int32 = 0;
      let blind: Int32 = 0;
      let i: Int32 = 0;
      while i < n {
        let m: ref<AVFCrew> = this.m_crew[i];
        if IsDefined(m.npc) {
          this.CancelCrewCmd(m, false);
          this.CancelCrewCmd(m, true);
          if VehicleComponent.IsMountedToVehicle(this.m_gi, m.npc) {
            this.ForceOut(m.npc);
            this.LogAlways("crew: " + TDBID.ToStringDEBUG(m.npc.GetRecordID()) + " still seated at the teleport");
          };
          let spot: Vector4;
          let found: Bool = false;
          let k: Int32 = 0;
          while k < ArraySize(cand) && !found {
            let c: Vector4 = pos + fwd * cand[k].Y + right * cand[k].X;
            c.Z = pos.Z;
            found = this.CrewSpotOk(pos, c, veh, !vInside, used, spot);
            k += 1;
          };
          if !found {
            // nowhere checked out (V in water, on a ledge, boxed in): beside V, alternating right / left, on
            // V's own line (the ground V stands on is the only ground known to be good)
            spot = pos + right * (Cast<Float>(i / 2 + 1) * 0.9 * (i % 2 == 0 ? 1.0 : -1.0));
            spot.Z = pos.Z + 0.05;
            spot.W = 1.0;
            blind += 1;
          };
          ArrayPush(used, spot);
          GameInstance.GetTeleportationFacility(this.m_gi).Teleport(m.npc, spot, face);
          placed += 1;
        };
        i += 1;
      };
      this.LogAlways("crew: " + IntToString(placed) + " stood near V" + (blind > 0 ? ", " + IntToString(blind) + " without a checked spot" : "") + (IsDefined(veh) ? "" : " (charter gone)"));
    };
    ArrayClear(this.m_crew);
    this.m_crewState = 0;
    this.m_crewCheck = false;
  }

  private func TickCrew(dt: Float) -> Void {
    let veh: ref<VehicleObject> = this.AV();
    let p: ref<PlayerPuppet> = this.Player();
    // requests from the hooks
    if this.m_crewBoardReq {
      this.m_crewBoardReq = false;
      if IsDefined(veh) && IsDefined(this.m_pilotVeh) && !this.m_isNH {
        this.m_crewExitReq = 0;   // out and in again between two ticks: they stay
        this.BoardCrew(veh, this.m_crewBoardSlot);
      };
    };
    let ask: Int32 = this.m_crewExitReq;
    if ask != 0 {
      this.m_crewExitReq = 0;
      if ask == 2 && this.m_crewState == 1 {
        this.m_crewState = 2;
        this.m_crewT = 0.0;
        this.m_crewGroundT = 0.0;
        this.m_crewLastZ = IsDefined(p) ? p.GetWorldPosition().Z : 0.0;
        this.LogAlways("crew: V out in the air, followers stay aboard until V is on the ground");
      } else {
        if ask == 1 && (this.m_crewState == 1 || this.m_crewState == 2) {
          this.CrewOut();
        };
      };
    };
    if this.m_crewState == 0 {
      return;
    };
    this.m_crewT += dt;
    if !IsDefined(veh) && this.m_crewState != 3 {
      this.m_crewWhy = 6;
      this.CrewOut();
      return;
    };
    if this.m_crewState == 1 {
      if this.m_crewCheck && this.m_crewT >= 1.5 {
        this.m_crewCheck = false;
        let i: Int32 = 0;
        let fixed: Int32 = 0;
        while i < ArraySize(this.m_crew) {
          let m: ref<AVFCrew> = this.m_crew[i];
          if IsDefined(m.npc) && !VehicleComponent.IsMountedToVehicle(this.m_gi, m.npc) {
            this.CancelCrewCmd(m, true);   // or the AI carries the order out later, after the exit
            this.MountCrew(m, veh, true);
            fixed += 1;
          };
          i += 1;
        };
        this.LogAlways("crew: seated check at 1.5 s, " + IntToString(fixed) + " not seated by the AI command (low-level mount sent)");
      };
      return;
    };
    if this.m_crewState == 2 {
      // V got out in the air: wait until V stands still on something for 0.5 s (or 20 s). Not while V still
      // waits for the teleport beside the hull (V is on the roof then), not while V is falling past something.
      if !IsDefined(p) || this.m_exitTeleport || VehicleComponent.IsMountedToVehicle(this.m_gi, p) {
        this.m_crewGroundT = 0.0;
      } else {
        let pp: Vector4 = p.GetWorldPosition();
        let dz: Float = AbsF(pp.Z - this.m_crewLastZ);
        this.m_crewLastZ = pp.Z;
        let hit: TraceResult;
        let down: Bool = this.RayAny(new Vector4(pp.X, pp.Y, pp.Z + 0.3, 1.0), new Vector4(pp.X, pp.Y, pp.Z - 0.6, 1.0), hit);
        if down && dz < 1.0 * dt + 0.02 {
          this.m_crewGroundT += dt;
        } else {
          this.m_crewGroundT = 0.0;
        };
      };
      if this.m_crewGroundT >= 0.5 || this.m_crewT > 20.0 {
        this.m_crewWhy = this.m_crewGroundT >= 0.5 ? 2 : 7;
        this.CrewOut();
      };
      return;
    };
    // state 3: getting out
    let vInside: Bool = IsDefined(veh) && this.SeatedIn(p, veh.GetEntityID());
    if !vInside && !this.m_exitTeleport {
      this.m_crewReadyT += dt;   // V is out and has been put at the exit point
    } else {
      this.m_crewReadyT = 0.0;
    };
    let seated: Int32 = 0;
    let k: Int32 = 0;
    while k < ArraySize(this.m_crew) {
      let c: ref<AVFCrew> = this.m_crew[k];
      if IsDefined(c.npc) && VehicleComponent.IsMountedToVehicle(this.m_gi, c.npc) {
        seated += 1;
        if !this.m_crewForced && this.m_crewT >= 0.5 {
          this.CancelCrewCmd(c, false);
          this.ForceOut(c.npc);
        };
      };
      k += 1;
    };
    if !this.m_crewForced && this.m_crewT >= 0.5 {
      this.m_crewForced = true;
      if seated > 0 {
        this.LogAlways("crew: " + IntToString(seated) + " not out by the AI command at 0.5 s (low-level unmount sent)");
      };
    };
    let ready: Bool = this.m_crewReadyT >= 0.3 && this.m_crewT >= 0.3 && (seated == 0 || this.m_crewT >= 1.5);
    if ready || this.m_crewT >= 6.0 {
      if !ready {
        this.LogAlways("crew: 6 s and " + (vInside ? "V is still aboard" : "not everyone is out") + ", placed anyway");
      };
      this.PlaceCrew(vInside);
      // a send-away that waited for them
      if this.m_crewAfter {
        this.m_crewAfter = false;
        if Equals(this.m_state, AVFState.Parked) || Equals(this.m_state, AVFState.Arriving) {
          this.SendAway(this.m_crewAfterAbandoned ? "abandoned" : "sent away");
        };
      };
    };
  }

  // ---------------------------------------------------------------- hover hold

  private func StartHover(veh: ref<VehicleObject>, model: ref<AVFModel>, isNH: Bool) -> Bool {
    if !IsDefined(veh) || !IsDefined(model) || veh.IsDestroyed() || !this.m_flight.bound || !this.m_flight.engaged || !Equals(this.m_flight.vehID, veh.GetEntityID()) {
      return false;
    };
    this.m_hoverOn = true;
    this.m_hoverVeh = veh;
    this.m_hoverID = veh.GetEntityID();
    this.m_hoverModel = model;
    this.m_hoverNH = isNH;
    this.m_hoverChkT = 0.0;
    this.m_hoverLand = false;
    this.Log("hover hold: " + model.name + " at " + FloatToStringPrec(this.m_flight.speed * 3.6, 0) + " km/h, " + (this.m_flight.aglValid ? FloatToStringPrec(this.m_flight.agl, 0) + " m over the ground" : "no ground below"));
    return true;
  }

  // drop = back on the game's physics (it falls). Otherwise whoever takes the aircraft over keeps it engaged.
  private func EndHover(drop: Bool, why: String) -> Void {
    if !this.m_hoverOn {
      return;
    };
    this.m_hoverOn = false;
    this.m_hoverVeh = null;
    if this.m_hoverLand {
      this.m_hoverLand = false;
      this.m_auto.Stop();
    };
    if drop && this.m_flight.bound && Equals(this.m_flight.vehID, this.m_hoverID) {
      this.m_flight.Disengage();
      if this.m_hoverNH {
        this.m_flight.Release();
      };
    };
    this.Log("hover hold over: " + why + (drop ? " (back on game physics)" : ""));
  }

  private func TickHover(dt: Float) -> Void {
    if !this.m_hoverOn {
      return;
    };
    let veh: ref<VehicleObject> = this.m_hoverVeh;
    if !IsDefined(veh) {
      // streamed out or deleted
      if this.m_flight.bound && Equals(this.m_flight.vehID, this.m_hoverID) {
        this.m_flight.Release();
      };
      this.EndHover(false, "the aircraft is gone");
      return;
    };
    if !this.m_flight.bound || !this.m_flight.engaged || !Equals(this.m_flight.vehID, this.m_hoverID) || !this.m_hoverNH && NotEquals(this.m_state, AVFState.Parked) {
      this.EndHover(false, "flight control is no longer on it");
      return;
    };
    if veh.IsDestroyed() {
      this.EndHover(true, "destroyed");
      return;
    };
    let m: ref<AVFModel> = this.m_hoverModel;
    let cmd: ref<AVFCmd> = this.m_cmd;
    // stop as quickly as with V on board (hover brake, V's vertical speed setting), then hold the altitude
    this.m_flight.vScale = Cast<Float>(this.m_settings.verticalSpeed) / 100.0;
    this.m_flight.UpdateAGL(dt, false);
    if this.m_hoverLand && !this.m_auto.on {
      // V sat down in another aircraft: its pilot seat reset the (single) autopilot
      this.m_hoverLand = false;
      this.Log("hover landing dropped: the autopilot was reset");
    };
    let restH: Float = this.m_hoverNH ? this.m_nhRest : this.RestFor(m);
    if this.m_hoverLand {
      let vsL: Float = this.m_flight.vScale;
      let res: Int32 = this.m_auto.Step(dt, veh, m, this.m_flight, cmd, MinF(MinF(Cast<Float>(this.m_settings.autopilotSpeed) / 3.6, 30.0), this.VmaxEff(m)), restH, vsL);
      if StrLen(this.m_auto.note) > 0 {
        this.Log(this.m_auto.note);
      };
      if res == 2 {
        this.m_hoverLand = false;
        this.m_auto.Stop();
        this.m_hud.Message("Landing called off, your " + m.name + " holds its position. " + this.m_auto.reason, 6.0);
        this.Log("hover landing called off: " + this.m_auto.reason);
      } else {
        // never come down on V: wait above while V stands under the hull. Build 19: the hull's real outline + 1 m
        // (the old circle of half the length + 2 m would have stopped every landing 3 m from V's feet)
        if this.m_auto.Descending() && cmd.vz < 0.0 && this.VUnderHull(veh, m, 1.0) {
          cmd.vz = 0.0;
        };
        // build 20: never onto a car, an NPC or a prop: waits 1 m above it; still there after 6 s = another spot
        // near V (StartFetch again: it climbs, flies over and comes down there)
        if !this.m_hoverNH && this.m_auto.Descending() {
          let hG: Float = this.m_flight.aglValid ? this.m_flight.agl - restH : 50.0;
          if this.ObstacleGuard(dt, veh, m, restH, hG, cmd, false) && this.m_obHoldT > 6.0 {
            this.m_obHoldT = 0.0;
            let ns: Vector4;
            let nf: Vector4;
            if this.FindSpot(m, ns, nf) && this.HDist(ns, this.m_auto.spot) > 3.0 {
              this.ObstacleClear();
              this.ResetTouchdown();
              this.m_auto.StartFetch(ns, nf, veh.GetWorldPosition(), this.m_flight, m);
              this.m_hud.Message("Your " + m.name + " moves to a clear spot next to you.", 4.0);
              this.LogAlways("obstacle: fetch moves to a new spot " + FloatToStringPrec(this.HDist(veh.GetWorldPosition(), ns), 0) + " m away");
            } else {
              this.LogAlways("obstacle: no other clear spot near V, waiting");
            };
          };
        } else {
          this.ObstacleClear();
        };
      };
    };
    if !this.m_hoverLand {
      cmd.vf = 0.0;
      cmd.vl = 0.0;
      cmd.vz = 0.0;
      cmd.yaw = 0.0;
      cmd.holdAlt = true;
      cmd.brakeBoost = true;
    };
    this.m_flight.Step(dt, cmd, this.VmaxEff(m));
    if this.m_flight.unresolvedT > 4.0 || this.m_flight.tumbleT > 2.0 {
      this.EndHover(true, this.m_flight.unresolvedT > 4.0 ? "the physics body never resolved" : "the aircraft tumbled");
      return;
    };
    if !this.m_hoverNH {
      this.m_fuelL += LerpF(this.m_flight.powerFrac, m.burnHover, m.burnMax) / 60.0 * dt;
    };
    // touchdown when it comes to V. Build 19: the charter by gear contact (Touchdown); the Night Hunter (a hover tank
    // that floats on its springs) keeps the old test (resting height, contact flag near the ground, blocked descent)
    if this.m_hoverLand {
      let h: Float = this.m_flight.aglValid ? this.m_flight.agl - restH : 50.0;
      let down: Bool = this.m_auto.Descending();
      let z: Float = veh.GetWorldPosition().Z;
      let landed: Bool;
      if this.m_hoverNH {
        this.BlockedDescent(dt, down && cmd.vz < 0.0 && h < 3.0, z);
        landed = down && (h < 0.3 || this.m_flight.IsOnGround() && h < 0.15 || this.m_blockT > 0.7);
      } else {
        landed = this.Touchdown(dt, (down && !cmd.holdAlt) ? cmd.vz : 0.0, h, z, this.RestKnown(m));
        this.TdTrace(dt, "fetch", veh, h, cmd.vz, cmd.holdAlt || !down);
      };
      if landed && this.m_flight.vzNow > -1.5 && this.m_flight.vzNow < 0.5 && AbsF(this.m_flight.vfNow) < 1.5 {
        this.LogAlways("touchdown: " + FloatToStringPrec(h, 2) + " m over the resting height " + FloatToStringPrec(restH, 2) + " m (" + this.TdWhy() + ", sinking " + FloatToStringPrec(-this.m_flight.vzNow, 2) + " m/s)");
        this.ResetTouchdown();
        this.HoverLanded(veh);
        return;
      };
    };
    // the game switches the vehicle and its engine off when the driver gets out: a hovering aircraft keeps running
    this.m_hoverChkT -= dt;
    if this.m_hoverChkT <= 0.0 {
      this.m_hoverChkT = 0.25;
      if !veh.IsEngineTurnedOn() {
        veh.TurnVehicleOn(true);
        veh.TurnEngineOn(true);
        this.m_thrustSent = -1.0;
      };
    };
  }

  private func HoverLanded(veh: ref<VehicleObject>) -> Void {
    let nh: Bool = this.m_hoverNH;
    let m: ref<AVFModel> = this.m_hoverModel;
    this.m_blockT = 0.0;
    this.EndHover(false, "landed");
    this.m_flight.Disengage();
    this.Param(veh, n"v_av_panzer_thrust", 0.0);
    this.Param(veh, n"v_av_panzer_speed", 0.0);
    this.Param(veh, n"v_av_panzer_rotation_speed", 0.0);
    this.m_thrustSent = 0.0;
    this.m_speedSent = 0.0;
    this.m_rotSent = 0.0;
    veh.TurnEngineOn(false);
    if nh {
      this.m_flight.Release();
      veh.TurnVehicleOn(false);
      this.m_hud.Message("The Night Hunter has landed.", 4.0);
    } else {
      this.m_restMeasureT = 1.5;
      this.m_tdAfterT = 3.0;
      this.m_tdAfterLogT = 0.0;
      this.m_awayT = 0.0;
      this.m_doorT = 0.0;   // build 19: the door opens at once when V stands next to it
      this.m_hud.Message("Your " + m.name + " has landed. Board: " + this.KeyLabel(this.m_settings.keyBoard) + " at the door. Send away: hold " + this.CallKeyName() + ".", 6.0);
    };
    this.LogAlways("fetch: " + m.name + " landed");
  }

  // Exit blocked + saving locked while airborne (an autosave in the air would load V without the aircraft).
  private func SetBlocked(on: Bool) -> Void {
    let p: ref<PlayerPuppet> = this.Player();
    if Equals(on, this.m_blocked) {
      return;
    };
    if on && !IsDefined(p) {
      return;
    };
    this.m_blocked = on;
    if on {
      if !this.m_settings.exitInAir {
        StatusEffectHelper.ApplyStatusEffect(p, t"GameplayRestriction.VehicleBlockExit");
      };
      SaveLocksManager.RequestSaveLockAdd(this.m_gi, n"CyberslopAVFlight");
    } else {
      // the save lock never depends on the player object: it must always come off
      if IsDefined(p) {
        StatusEffectHelper.RemoveStatusEffect(p, t"GameplayRestriction.VehicleBlockExit");
      };
      SaveLocksManager.RequestSaveLockRemove(this.m_gi, n"CyberslopAVFlight");
    };
  }

  // The piloted vehicle went away without an unmount event (deleted, streamed out, V pulled out by a scene,
  // a teleport or death): same cleanup as an unmount, so the save lock and the exit block never stay behind.
  private func PilotLost(why: String) -> Void {
    let crewAir: Bool = this.m_airborne;
    this.m_hadPilot = false;
    this.m_input.StopPilot();
    // only the piloted aircraft's own binding: the controller may be holding another aircraft in a hover
    if this.m_flight.bound && Equals(this.m_flight.vehID, this.m_pilotID) {
      let holds: Bool = false;
      if this.m_airborne {
        holds = this.StartHover(this.m_pilotVeh, this.m_pilotModel, this.m_isNH);
        if !holds {
          this.m_flight.Disengage();
        };
      };
      if this.m_isNH && !holds {
        this.m_flight.Release();
      };
    };
    this.m_airborne = false;
    this.SetBlocked(false);
    this.m_pilotVeh = null;
    if !this.m_isNH && Equals(this.m_state, AVFState.Piloting) {
      this.m_state = AVFState.Parked;
      this.m_exitTeleport = false;
      this.m_restMeasureT = 0.0;
      this.CrewAsk(crewAir ? 2 : 1, 5);   // build 22: the followers do not stay in an aircraft V has left
    };
    this.m_hud.Hide();
    this.m_auto.Stop();
    this.m_domeT = 0.0;
    this.m_domeOn = false;
    this.Log("pilot seat lost: " + why);
  }

  // ---------------------------------------------------------------- tick

  public func Tick(gen: Int32) -> Void {
    if !this.m_ticking || gen != this.m_tickGen {
      return;
    };
    let now: Float = this.Now();
    let et: EngineTime = GameInstance.GetSimTime(this.m_gi);
    let dt: Float = ClampF(EngineTime.ToFloat(et - this.m_lastET), 0.0, this.IdleTick() ? 0.5 : 0.1);
    this.m_lastET = et;
    this.m_lastTime = now;
    this.m_tickN += 1;
    this.m_tickLogT += dt;
    if this.m_tickN == 1 || this.m_tickLogT >= 5.0 {
      this.m_tickLogT = 0.0;
      this.Log("diag3 tick n=" + IntToString(this.m_tickN) + " state=" + IntToString(EnumInt(this.m_state)) + " dt=" + FloatToStringPrec(dt, 4) + " eta in " + FloatToStringPrec(this.m_etaAt - now, 1) + " inVehicle=" + ToString(this.PlayerInVehicle()));
    };
    if dt > 0.0 {
      this.TickCrew(dt);   // build 21
      this.TickCharter(dt, now);
      this.TickPilot(dt, now);
      this.TickHover(dt);
      this.TdAfter(dt);   // build 25, TEMPORARY
      this.m_hud.Age(dt);
      this.TickHud(dt, now);
      this.TickAudio(dt);
      if this.m_flight.bound {
        this.m_flight.Heartbeat(dt);
      };
    };
    if this.NeedsTick() {
      this.QueueTick();
    } else {
      this.m_ticking = false;
      this.m_hud.Hide();
    };
  }

  private func TickCharter(dt: Float, now: Float) -> Void {
    let veh: ref<VehicleObject>;
    switch this.m_state {
      case AVFState.EnRoute:
        if now >= this.m_etaAt && now >= this.m_retryAt {
          if this.PlayerInVehicle() {
            // never land next to a moving car (or while the Night Hunter holds the flight DLL)
            if !this.m_holdNotified {
              this.m_hud.Message("Your " + this.m_model.name + " is holding until you are on foot.", 4.0);
              this.m_holdNotified = true;
              this.Log("holding: V is in a vehicle");
            };
            this.m_retryAt = now + 3.0;
          } else {
            this.TrySpawn();
          };
        };
        break;
      case AVFState.Arriving:
        veh = this.AV();
        if !IsDefined(veh) {
          this.m_spawnWait += dt;
          if this.m_spawnWait > 15.0 {
            this.Log("AV never streamed in; refunding the call");
            GameInstance.GetTransactionSystem(this.m_gi).GiveItem(this.Player(), MarketSystem.Money(), this.m_quoteCost);
            this.p_open = false;
            this.Despawn();
          };
          return;
        };
        if this.CheckWreck(veh) {
          return;
        };
        if !this.m_flight.bound || !Equals(this.m_flight.vehID, this.m_avID) {
          if IsDefined(this.m_pilotVeh) && this.m_airborne {
            return;   // the DLL is flying the Night Hunter right now
          };
          // one flight controller: a Night Hunter left hovering comes down when the charter needs it
          this.EndHover(true, "the charter needs flight control");
          this.m_flight.Bind(veh, this.m_model);
          this.DisableDoors(veh);
          this.Log("parts placed: " + IntToString(AVFParts.Apply(veh, this.m_model.key)));
          this.m_partsT = 1.0;
          veh.TurnEngineOn(true);
          this.m_flight.Engage();
          this.m_volSent = -100.0;
        };
        if this.m_partsT > 0.0 {
          this.m_partsT -= dt;
          if this.m_partsT <= 0.0 {
            AVFParts.Apply(veh, this.m_model.key);
          };
        };
        this.AutoArrive(dt, veh);
        break;
      case AVFState.Parked:
        veh = this.AV();
        if !IsDefined(veh) {
          this.SettleBill("aircraft lost");
          this.Despawn();
          return;
        };
        if this.CheckWreck(veh) {
          return;
        };
        this.m_rentS += dt;
        this.TickParked(dt, veh);
        break;
      case AVFState.Piloting:
        veh = this.AV();
        if IsDefined(veh) && this.CheckWreck(veh) {
          return;
        };
        this.m_rentS += dt;
        if !this.m_airborne {
          this.MeasureRest(dt);
        };
        break;
      case AVFState.Departing:
        veh = this.AV();
        if !IsDefined(veh) {
          this.Despawn();
          return;
        };
        this.AutoDepart(dt, veh);
        break;
      case AVFState.Wreck:
        this.m_wreckT += dt;
        veh = this.AV();
        if !IsDefined(veh) {
          this.Despawn();
        } else {
          // never delete the wreck with V still inside it
          if !this.InCharterSeat() && (this.m_wreckT > 120.0 || this.HDist(veh.GetWorldPosition(), this.Player().GetWorldPosition()) > 150.0) {
            this.Despawn();
          };
        };
        break;
      default:
        break;
    };
    // the open meter goes into the save once a second
    if this.p_open {
      this.m_saveT -= dt;
      if this.m_saveT <= 0.0 {
        this.m_saveT = 1.0;
        this.p_due = this.MeterCost();
      };
    };
  }

  private func CheckWreck(veh: ref<VehicleObject>) -> Bool {
    if !veh.IsDestroyed() {
      return false;
    };
    if this.m_flight.bound && Equals(this.m_flight.vehID, this.m_avID) {
      this.m_flight.Release();
    };
    this.SetBlocked(false);
    let bill: String = this.SettleBillText("destroyed");
    if this.m_settings.liability && IsDefined(this.m_model) {
      let ded: Int32 = RoundF(this.m_model.hullValue * 0.1);
      let paid: Int32 = this.TakeMoney(ded, "AV charter " + this.m_model.name + " (deductible)");
      this.m_hud.Message("Charter aircraft destroyed. Insurance deductible: " + AVFSystem.Eddies(paid) + " eb." + (StrLen(bill) > 0 ? " " + bill : ""), 8.0);
      this.Log("destroyed, deductible " + IntToString(paid));
    } else {
      if StrLen(bill) > 0 {
        this.m_hud.Message("Charter aircraft destroyed. " + bill, 7.0);
      };
    };
    this.m_state = AVFState.Wreck;
    this.m_wreckT = 0.0;
    this.CrewAsk(1, 4);   // build 22: out of the wreck
    return true;
  }

  private func TickParked(dt: Float, veh: ref<VehicleObject>) -> Void {
    let p: ref<PlayerPuppet> = this.Player();
    if !IsDefined(p) {
      return;
    };
    // after getting out: stand V at the aircraft's exit point (DAV's exit), once the unmount is done
    if this.m_exitTeleport && !VehicleComponent.IsMountedToVehicle(this.m_gi, p) {
      this.m_exitTeleport = false;
      let exLocal: Vector3 = this.m_model.exitPoint;
      if this.m_exitAir {
        // build 19: out in the air: beside the hull and clear of it (DAV's exit point is under the wing on the
        // wider models), at the bottom of the hull; V falls from there instead of standing on the roof
        exLocal = new Vector3(-(this.m_model.width * 0.5 + 1.3), 0.0, MinF(exLocal.Z, 0.0));
      };
      if this.m_seatRight {
        exLocal = new Vector3(-exLocal.X, exLocal.Y, exLocal.Z);
      };
      let ex: Vector4 = this.LocalToWorld(veh, exLocal);
      let rot: EulerAngles = veh.GetWorldOrientation().ToEulerAngles();
      let face: EulerAngles;
      face.Yaw = this.m_seatRight ? rot.Yaw - 90.0 : rot.Yaw + 90.0;
      GameInstance.GetTeleportationFacility(this.m_gi).Teleport(p, ex, face);
      if this.m_exitAir {
        this.LogAlways("out in the air: V dropped beside the hull, " + (this.m_flight.aglValid ? FloatToStringPrec(this.m_flight.agl, 0) + " m over the ground" : "no ground below"));
      };
      this.m_exitAir = false;
    };
    this.MeasureRest(dt);
    if this.m_doorAirT > 0.0 {
      this.m_doorAirT -= dt;
      if this.m_doorAirT <= 0.0 && this.m_hoverOn {
        this.CloseDoor(veh);   // build 24: held in the air after V got out: the door closes again
      };
    };
    this.TickDoor(dt, veh, p);
    let d: Float = this.HDist(veh.GetWorldPosition(), p.GetWorldPosition());
    if this.m_hoverLand {
      this.m_awayT = 0.0;   // build 19: on its way to V
    } else if d > 150.0 && !VehicleComponent.IsMountedToVehicle(this.m_gi, p) || d > 600.0 {
      this.m_awayT += dt;
      if this.m_awayT > 60.0 {
        this.m_billPrefix = "Your charter left after waiting a minute without you. ";
        this.SendAway("abandoned");
      };
    } else {
      this.m_awayT = 0.0;
    };
  }

  // Resting height of this aircraft over the ground below it, measured once it has settled on its gear
  // (1.5 s after a landing). The touchdown test and the flare use it.
  private func MeasureRest(dt: Float) -> Void {
    if this.m_restMeasureT <= 0.0 {
      return;
    };
    this.m_restMeasureT -= dt;
    if this.m_restMeasureT > 0.0 {
      return;
    };
    let m: ref<AVFModel> = this.m_model;
    if !IsDefined(m) || m.index < 0 || m.index >= ArraySize(this.m_restBy) {
      return;
    };
    if this.m_flight.bound && Equals(this.m_flight.vehID, this.m_avID) && !this.m_flight.engaged {
      this.m_flight.UpdateAGL(dt, true);
      if this.m_flight.aglValid {
        // build 20: per model, and one odd reading never moves it (11-24 11:11: 1.00 m once, then 0.66 m again).
        // A reading close to the known value is blended in; a different one is taken only when the next agrees.
        let v: Float = this.m_flight.agl;
        let k: Int32 = m.index;
        let cur: Float = this.m_restBy[k];
        if v < 0.2 || v > 4.0 {
          this.LogAlways("rest height " + FloatToStringPrec(v, 2) + " m ignored (" + m.name + ")");
        } else {
          if cur <= 0.0 {
            this.m_restBy[k] = v;
            this.LogAlways("rest height " + FloatToStringPrec(v, 2) + " m learned (" + m.name + ")");
          } else {
            if AbsF(v - cur) <= 0.12 {
              this.m_restBy[k] = 0.7 * cur + 0.3 * v;
              this.m_restCand[k] = -1.0;
              this.LogAlways("rest height " + FloatToStringPrec(v, 2) + " m, now " + FloatToStringPrec(this.m_restBy[k], 2) + " (" + m.name + ")");
            } else {
              if this.m_restCand[k] > 0.0 && AbsF(v - this.m_restCand[k]) <= 0.05 {
                this.m_restBy[k] = v;
                this.m_restCand[k] = -1.0;
                this.LogAlways("rest height " + FloatToStringPrec(v, 2) + " m twice in a row, taken (" + m.name + ", was " + FloatToStringPrec(cur, 2) + ")");
              } else {
                this.m_restCand[k] = v;
                this.LogAlways("rest height " + FloatToStringPrec(v, 2) + " m differs, kept " + FloatToStringPrec(cur, 2) + " (" + m.name + ")");
              };
            };
          };
        };
      };
    };
  }

  // ---------------------------------------------------------------- auto flights

  private func AutoArrive(dt: Float, veh: ref<VehicleObject>) -> Void {
    let m: ref<AVFModel> = this.m_model;
    let cmd: ref<AVFCmd> = this.m_cmd;
    this.m_flight.vScale = 1.0;   // the unmanned flights keep the aircraft's own vertical rates
    let pos: Vector4 = veh.GetWorldPosition();
    let fwd: Vector4 = veh.GetWorldForward();
    let fl: Float = MaxF(SqrtF(fwd.X * fwd.X + fwd.Y * fwd.Y), 0.05);
    let fx: Float = fwd.X / fl;
    let fy: Float = fwd.Y / fl;
    this.m_phaseT += dt;
    this.m_flight.UpdateAGL(dt, false);
    cmd.brakeBoost = false;
    if this.m_phase == 0 {
      let dx: Float = this.m_approach.X - pos.X;
      let dy: Float = this.m_approach.Y - pos.Y;
      let dh: Float = SqrtF(dx * dx + dy * dy);
      let dF: Float = dx * fx + dy * fy;
      let dR: Float = dx * fy - dy * fx;
      let ang: Float = AtanF(dR, dF);
      let s: Float = MinF(MinF(40.0, this.VmaxEff(m) * 0.5), SqrtF(2.0 * 0.6 * m.brake * MaxF(dh - 2.0, 0.0)));
      cmd.vf = s * MaxF(0.0, CosF(ang));
      cmd.vl = 0.0;
      cmd.yaw = ClampF(1.5 * ang, -m.yawRate, m.yawRate);
      cmd.holdAlt = false;
      // stay on the straight line from the spawn point to the approach point: that line was ray-checked
      let zLine: Float = this.m_approach.Z + (this.m_glideZ0 - this.m_approach.Z) * ClampF(dh / this.m_glideD0, 0.0, 1.0);
      cmd.vz = ClampF(0.8 * (zLine - pos.Z), -m.descent, m.climb * 0.6);
      if dh < 4.0 && this.m_flight.speed < 2.5 || this.m_phaseT > 90.0 {
        this.m_phase = 1;
        this.m_phaseT = 0.0;
      };
    } else {
      let ex: Float = this.m_spot.X - pos.X;
      let ey: Float = this.m_spot.Y - pos.Y;
      cmd.vf = ClampF(0.6 * (ex * fx + ey * fy), -3.0, 3.0);
      cmd.vl = ClampF(0.6 * (ex * fy - ey * fx), -3.0, 3.0);
      // build 19: turn to the landing heading (door side towards V) on the way down, done before 8 m
      let herr: Float = this.HeadingErr(veh, this.m_spotFwd);
      cmd.yaw = ClampF(1.5 * herr, -m.yawRate, m.yawRate);
      cmd.holdAlt = false;
      let rest: Float = this.RestFor(m);
      let h: Float = this.m_flight.aglValid ? this.m_flight.agl - rest : 20.0;
      // build 20: a steady 0.3 m/s for the last 0.7 m, handed back at the resting height (Touchdown)
      cmd.vz = -MaxF(0.3, MinF(m.descent * 0.7, 0.45 * h));
      if AbsF(herr) > 0.14 && h < 8.0 {
        cmd.vz = ClampF(0.8 * (8.0 - h), 0.0, 2.0);   // still turning: not lower than 8 m, the hull would sweep over V
      };
      // build 20: moved to another spot (an obstacle): up to 6 m before it moves over there
      if this.HDist(pos, this.m_spot) > 2.5 && h < 6.0 {
        cmd.vf = 0.0;
        cmd.vl = 0.0;
        cmd.vz = MaxF(cmd.vz, ClampF(0.8 * (6.5 - h), 0.0, 2.0));
      };
      if cmd.vz < 0.0 && this.VUnderHull(veh, m, 1.0) {
        cmd.vz = 0.0;   // never come down on V
      };
      // build 20: never onto a car, an NPC or a prop: waits 1 m above it; still there after 6 s = another spot
      if this.ObstacleGuard(dt, veh, m, rest, h, cmd, false) && this.m_obHoldT > 6.0 {
        this.m_obHoldT = 0.0;
        let ns: Vector4;
        let nf: Vector4;
        if this.FindSpot(m, ns, nf) && this.HDist(ns, this.m_spot) > 3.0 {
          this.m_spot = ns;
          this.m_spotFwd = nf;
          this.m_phaseT = 0.0;
          this.ObstacleClear();
          this.m_hud.Message("Your " + m.name + " moves to a clear spot next to you.", 4.0);
          this.LogAlways("obstacle: new landing spot " + FloatToStringPrec(this.HDist(pos, ns), 0) + " m away");
        } else {
          this.LogAlways("obstacle: no other clear spot near V, waiting");
        };
      };
      this.TdTrace(dt, "arrival", veh, h, cmd.vz, false);
      if this.m_phaseT > 60.0 && h > 3.0 {
        this.AbortArrival("the descent timed out " + FloatToStringPrec(h, 0) + " m above the ground");
        return;
      };
      if this.m_phaseT > 1.0 && this.Touchdown(dt, cmd.vz, h, pos.Z, this.RestKnown(m)) || this.m_phaseT > 60.0 && !this.VUnderHull(veh, m, 0.5) && !this.m_obOn {
        this.LogAlways("touchdown: " + FloatToStringPrec(h, 2) + " m over the resting height " + FloatToStringPrec(rest, 2) + " m" + (this.RestKnown(m) ? "" : " (guessed)") + " (" + (this.m_phaseT > 60.0 && this.m_tdWhy == 0 ? "60 s timeout" : this.TdWhy()) + "), heading off by " + FloatToStringPrec(AbsF(herr) * 57.3, 0) + " deg");
        this.ResetTouchdown();
        this.m_blockT = 0.0;
        this.m_flight.Disengage();
        veh.TurnEngineOn(false);
        this.m_state = AVFState.Parked;
        this.m_restMeasureT = 1.5;
        this.m_tdAfterT = 3.0;
        this.m_tdAfterLogT = 0.0;
        this.m_awayT = 0.0;
        this.m_doorT = 0.0;
        this.m_hud.Message("Your " + m.name + " has landed. Board: " + this.KeyLabel(this.m_settings.keyBoard) + " at the door. Send away: hold " + this.CallKeyName() + ".", 6.0);
        this.LogAlways("landed for V after " + FloatToStringPrec(this.m_phaseT, 1) + " s descent");
        return;
      };
    };
    this.m_flight.Step(dt, cmd, this.VmaxEff(m));
    // watchdog for the unmanned approach: no physics body or a tumble -> abort, refund, never drop a wreck on V
    if this.m_flight.unresolvedT > 4.0 || this.m_flight.tumbleT > 2.0 {
      this.AbortArrival(this.m_flight.unresolvedT > 4.0 ? "the physics body never resolved" : "the aircraft tumbled");
    };
  }

  // Blocked descent, by height: sinking is asked and the height has not dropped 5 cm for m_blockT seconds.
  // By height, not by speed: in DLL mode 2 the measured speed can be the speed that was just written.
  private func BlockedDescent(dt: Float, active: Bool, z: Float) -> Void {
    if !active {
      this.m_blockOn = false;
      this.m_blockT = 0.0;
      return;
    };
    if !this.m_blockOn || this.m_blockZ - z > 0.05 {
      this.m_blockOn = true;
      this.m_blockZ = z;
      this.m_blockT = 0.0;
      return;
    };
    this.m_blockT += dt;
  }

  private func AbortArrival(why: String) -> Void {
    this.Log("arrival aborted: " + why + "; call refunded");
    let p: ref<PlayerPuppet> = this.Player();
    if IsDefined(p) {
      GameInstance.GetTransactionSystem(this.m_gi).GiveItem(p, MarketSystem.Money(), this.m_quoteCost);
    };
    this.p_open = false;
    this.m_hud.Message("Your charter aborted its approach (flight control fault). The call was refunded.", 6.0);
    this.Despawn();
  }

  // build 15: top of the tallest known building column (height map, world Z) along the departure line from pos,
  // three lanes 15 m apart, every 20 m from 20 m to ahead m. -1 = nothing known there.
  private func DepartTopAhead(pos: Vector4, ahead: Float) -> Float {
    if !IsDefined(this.m_departMap) {
      this.m_departMap = new AVFHeights();
    };
    let top: Float = -1.0;
    let k: Int32 = -1;
    while k <= 1 {
      let off: Float = Cast<Float>(k) * 15.0;
      let d: Float = 20.0;
      while d <= ahead {
        top = MaxF(top, this.m_departMap.At(pos.X + this.m_departDir.X * d - this.m_departDir.Y * off, pos.Y + this.m_departDir.Y * d + this.m_departDir.X * off));
        d += 20.0;
      };
      k += 1;
    };
    return top;
  }

  private func AutoDepart(dt: Float, veh: ref<VehicleObject>) -> Void {
    let m: ref<AVFModel> = this.m_model;
    let cmd: ref<AVFCmd> = this.m_cmd;
    this.m_flight.vScale = 1.0;
    let fwd: Vector4 = veh.GetWorldForward();
    let fl: Float = MaxF(SqrtF(fwd.X * fwd.X + fwd.Y * fwd.Y), 0.05);
    let fx: Float = fwd.X / fl;
    let fy: Float = fwd.Y / fl;
    this.m_phaseT += dt;
    this.m_flight.UpdateAGL(dt, false);
    cmd.brakeBoost = false;
    cmd.vl = 0.0;
    let pos: Vector4 = veh.GetWorldPosition();
    let climbV: Float = MinF(m.climb * 0.6, 6.0);
    if this.m_phase == 10 {
      cmd.vf = 0.0;
      cmd.yaw = 0.0;
      cmd.holdAlt = false;
      cmd.vz = climbV;
      // build 15: also clear the tallest known building on the way out (+ 25 m); time limit grows with the climb
      let clearZ: Float = this.m_departTopZ >= 0.0 ? this.m_departTopZ + 25.0 : -10000.0;
      let limitT: Float = 14.0;
      if clearZ > pos.Z {
        limitT = ClampF((clearZ - pos.Z) / MaxF(climbV, 1.0) + 6.0, 14.0, 60.0);
      };
      if this.m_flight.agl > 60.0 && pos.Z >= clearZ || this.m_phaseT > limitT {
        this.Log("departure: climb done at " + FloatToStringPrec(pos.Z, 0) + " m (" + FloatToStringPrec(this.m_phaseT, 1) + " s), heading out");
        this.m_phase = 11;
        this.m_phaseT = 0.0;
      };
    } else {
      // build 15: every 0.5 s look 150 m ahead; a known building less than 20 m under the hull = stop and climb
      this.m_departScanT -= dt;
      if this.m_departScanT <= 0.0 {
        this.m_departScanT = 0.5;
        let top: Float = this.DepartTopAhead(pos, 150.0);
        let blocked: Bool = top >= 0.0 && top + 20.0 > pos.Z;
        if blocked && !this.m_departBlocked {
          this.Log("departure: building ahead (top " + FloatToStringPrec(top, 0) + " m, AV at " + FloatToStringPrec(pos.Z, 0) + " m), climbing first");
        };
        this.m_departBlocked = blocked;
      };
      if this.m_departBlocked && this.m_departBlockedT < 30.0 {
        this.m_departBlockedT += dt;
        this.m_phaseT -= dt;   // the 10 s fly-out starts again once the way is clear
      } else {
        this.m_departBlocked = false;
      };
    };
    if this.m_phase == 11 && this.m_departBlocked {
      cmd.vf = 0.0;
      cmd.yaw = 0.0;
      cmd.holdAlt = false;
      cmd.vz = climbV;
    } else if this.m_phase == 11 {
      let dF: Float = this.m_departDir.X * fx + this.m_departDir.Y * fy;
      let dR: Float = this.m_departDir.X * fy - this.m_departDir.Y * fx;
      let ang: Float = AtanF(dR, dF);
      cmd.yaw = ClampF(1.5 * ang, -m.yawRate, m.yawRate);
      cmd.vf = MinF(45.0, this.VmaxEff(m)) * MaxF(0.0, CosF(ang));
      cmd.holdAlt = false;
      cmd.vz = 2.0;
      let p: ref<PlayerPuppet> = this.Player();
      if this.m_phaseT > 10.0 || IsDefined(p) && this.HDist(veh.GetWorldPosition(), p.GetWorldPosition()) > 350.0 {
        this.Despawn();
        return;
      };
    };
    this.m_flight.Step(dt, cmd, this.VmaxEff(m));
    if this.m_flight.unresolvedT > 4.0 || this.m_flight.tumbleT > 2.0 {
      this.Log("departure aborted (flight control fault): despawned");
      this.Despawn();
    };
  }

  // ---------------------------------------------------------------- piloting

  private func Expo(v: Float, dead: Float, e: Float) -> Float {
    let a: Float = AbsF(v);
    if a <= dead {
      return 0.0;
    };
    let n: Float = (a - dead) / (1.0 - dead);
    let r: Float = PowF(n, e);
    return v < 0.0 ? -r : r;
  }

  private func LeverStep(v: Float) -> Float {
    return AbsF(v) < 8.4 ? 1.389 : 2.778;   // a tap: 5 km/h below 30 km/h, 10 km/h above
  }

  private func TickPilot(dt: Float, now: Float) -> Void {
    let veh: ref<VehicleObject> = this.m_pilotVeh;
    if !IsDefined(veh) {
      if this.m_hadPilot {
        this.PilotLost("the vehicle is gone");
      };
      return;
    };
    // V no longer mounted for a full second (after the boarding animation): the unmount event was missed
    this.m_pilotT += dt;
    if this.m_pilotT > 4.0 && !this.PlayerInVehicle() {
      this.m_lostT += dt;
      if this.m_lostT > 1.0 {
        this.PilotLost("V is not in a vehicle any more");
        return;
      };
    } else {
      this.m_lostT = 0.0;
    };
    if veh.IsDestroyed() {
      if this.m_airborne {
        this.m_flight.Disengage();
        this.m_airborne = false;
      };
      this.SetBlocked(false);
      return;
    };
    // build 24: V started getting out: the door opens now; no exit after all within 8 s = it closes again in flight
    if !this.m_isNH {
      if this.m_exitDoorReq {
        this.m_exitDoorReq = false;
        if !Equals(this.DoorState(veh), VehicleDoorState.Open) {
          this.SendDoor(veh, true);
        };
        this.m_exitDoorT = 8.0;
      } else {
        if this.m_exitDoorT > 0.0 {
          this.m_exitDoorT -= dt;
          if this.m_exitDoorT <= 0.0 && this.m_airborne {
            this.CloseDoor(veh);
          };
        };
      };
    };
    let m: ref<AVFModel> = this.m_pilotModel;
    let s: ref<AVFSettings> = this.m_settings;
    let inp: ref<AVFInput> = this.m_input;
    let pad: Bool = inp.lastPad;
    // build 16: radio list / vehicle list / a menu open: the left stick and A navigate it, they don't fly
    let padUi: Bool = pad && this.UiBusy();
    let vmaxEff: Float = this.VmaxEff(m);
    let vs: Float = Cast<Float>(s.verticalSpeed) / 100.0;
    this.m_flight.vScale = vs;
    if this.m_domeT > 0.0 {
      this.m_domeT -= dt;
      if this.m_domeT <= 0.0 {
        AVFParts.SetDome(this.m_gi, veh, true);
        this.m_domeOn = true;
        this.Log("crystal dome on");
      };
    };
    // autopilot key: a 0.5 s hold switches it on or off, once per hold
    // a menu, the radio list or the vehicle list is open: its navigation (stick, D-pad up, A) is not flying
    let ui: Bool = (this.m_auto.on || inp.ap) && this.UiBusy();
    let apHeld: Bool = inp.HeldAp() > 0.5;
    if !inp.ap {
      this.m_apLatch = false;
    };
    if ui && inp.ap {
      this.m_apLatch = true;   // D-pad up scrolls the radio list: a hold that touched it never toggles
    };
    let apToggle: Bool = apHeld && !this.m_apLatch;
    if apToggle {
      this.m_apLatch = true;
    };

    // ---- inputs, smoothed
    let steerT: Float;
    let liftT: Float;
    if pad {
      steerT = padUi ? 0.0 : this.Expo(inp.lx, 0.12, 1.6);
      let ly: Float = s.invertClimb ? -inp.ly : inp.ly;
      liftT = padUi ? 0.0 : this.Expo(ly, 0.15, 1.4);
      this.m_steer = steerT;
      this.m_lift = liftT;
    } else {
      steerT = (inp.right ? 1.0 : 0.0) - (inp.left ? 1.0 : 0.0);
      liftT = (inp.climb ? 1.0 : 0.0) - (inp.descend ? 1.0 : 0.0);
      this.m_steer = this.Approach(this.m_steer, steerT, 3.0 * dt);
      this.m_lift = this.Approach(this.m_lift, liftT, 4.0 * dt);
    };
    let hover: Bool = inp.hover || inp.padHover && !padUi;

    // ---- throttle target
    if !pad || EnumInt(s.padThrottle) == 1 {
      // lever: taps step it, a held key ramps it at about the aircraft's real acceleration
      while inp.tapsUp > 0 {
        this.m_vSet += this.LeverStep(this.m_vSet);
        inp.tapsUp -= 1;
      };
      while inp.tapsDown > 0 {
        let nv: Float = this.m_vSet - this.LeverStep(this.m_vSet);
        if this.m_vSet > 0.01 && nv < 0.0 {
          nv = 0.0;
        };
        this.m_vSet = nv;
        inp.tapsDown -= 1;
      };
      let upHeld: Bool = inp.HeldUp() > 0.25 || pad && inp.rt > 0.1;
      let downHeld: Bool = inp.HeldDown() > 0.25 || pad && inp.lt > 0.1;
      let rate: Float = pad ? MaxF(inp.rt, inp.lt) : 1.0;
      if upHeld && !downHeld {
        let avail: Float = this.m_vSet >= 0.0 ? m.accel * MaxF(0.12, 1.0 - (this.m_vSet / vmaxEff) * (this.m_vSet / vmaxEff)) : m.brake;
        this.m_vSet += MaxF(1.5, 0.8 * avail) * rate * dt;
      };
      if downHeld && !upHeld {
        let nv2: Float = this.m_vSet - MaxF(2.0, 0.8 * m.brake) * rate * dt;
        if this.m_zeroLatch {
          nv2 = 0.0;             // stopped at zero during this hold
        } else {
          if this.m_vSet > 0.0 && nv2 <= 0.0 {
            nv2 = 0.0;
            this.m_zeroLatch = true;   // release and press again to reverse
          };
        };
        this.m_vSet = nv2;
      };
      if !downHeld {
        this.m_zeroLatch = false;
      };
      this.m_vSet = ClampF(this.m_vSet, -8.3, vmaxEff);
    } else {
      // proportional trigger: travel = speed (squared for fine control low down)
      this.m_vSet = vmaxEff * PowF(inp.rt, 2.2) - 8.3 * PowF(inp.lt, 2.0);
    };

    if !this.m_airborne {
      if !this.m_isNH {
        this.m_flight.UpdateAGL(dt, false);   // the Night Hunter is only bound from take-off on
      };
      if this.m_engineOffT > 0.0 && !this.m_isNH {
        this.m_engineOffT -= dt;
        if this.m_engineOffT <= 0.0 {
          veh.TurnEngineOn(false);
        };
      };
      // a landed charter is a car record and W / S are also car throttle: if the game restarts the engine on
      // such an input, switch it off again (twice a second at most), so the aircraft never drives as a car
      if !this.m_isNH && this.m_engineOffT <= 0.0 {
        this.m_engineChkT -= dt;
        if this.m_engineChkT <= 0.0 {
          this.m_engineChkT = 0.5;
          if veh.IsEngineTurnedOn() {
            veh.TurnEngineOn(false);
            if !this.m_engineLogged {
              this.m_engineLogged = true;
              this.Log("landed: the game restarted the engine, switched off again");
            };
          };
        };
      };
      if apToggle {
        this.StartAutopilot(veh);   // takes off first
        return;
      };
      // take off: hold climb
      if this.m_lift > 0.5 {
        this.m_takeoffT += dt;
      } else {
        this.m_takeoffT = 0.0;
      };
      if this.m_takeoffT > 0.25 {
        this.TakeOff(veh);
      };
      return;
    };

    // ---- airborne
    this.m_airT += dt;
    this.m_flight.UpdateAGL(dt, false);
    let cmd: ref<AVFCmd> = this.m_cmd;
    let restH: Float = this.m_isNH ? this.m_nhRest : this.RestFor(m);
    let h: Float = this.m_flight.aglValid ? this.m_flight.agl - restH : 50.0;
    let auto: ref<AVFAutopilot> = this.m_auto;
    if apToggle {
      if auto.on {
        this.StopAutopilot("Autopilot off. You have control.", false);
      } else {
        this.StartAutopilot(veh);
      };
    };
    // V, 2026-11-22: no flight control interrupts the autopilot, only its own key switches it off
    if hover {
      this.m_vSet = 0.0;
      if pad {
        cmd.vf = 5.0 * this.Expo(inp.ly, 0.15, 1.4);
        cmd.vl = 5.0 * this.Expo(inp.lx, 0.12, 1.4);
      } else {
        cmd.vf = 5.0 * ((inp.up ? 1.0 : 0.0) - (inp.down ? 1.0 : 0.0));
        cmd.vl = 5.0 * ((inp.right ? 1.0 : 0.0) - (inp.left ? 1.0 : 0.0));
      };
      cmd.yaw = 0.0;
      cmd.brakeBoost = true;
    } else {
      cmd.vf = this.m_vSet;
      cmd.vl = 0.0;
      cmd.yaw = this.m_steer * m.yawRate;
      cmd.brakeBoost = false;
    };
    let lift: Float = this.m_lift;
    if hover && pad {
      lift = inp.rt - inp.lt;   // triggers lift / lower in hover, slow
    };
    if AbsF(lift) > 0.05 {
      cmd.holdAlt = false;
      let k: Float = hover ? 0.5 : 1.0;
      cmd.vz = lift > 0.0 ? lift * m.climb * k * vs : lift * m.descent * k * vs;
      if cmd.vz < 0.0 {
        cmd.vz = MaxF(cmd.vz, -AVFFlight.Flare(h, m.descent * vs, vs));   // flare: 0.3 m/s at the ground (build 20)
      };
    } else {
      cmd.holdAlt = true;
    };
    // build 19: controls let go just over the ground (under 0.5 m over the resting height), nearly stopped: it settles
    // onto its gear by itself (build 20: 0.3 m/s) instead of hanging there
    if !this.m_isNH && !auto.on && cmd.holdAlt && h < 0.5 && AbsF(this.m_flight.vfNow) < 1.0 && AbsF(this.m_vSet) < 0.5 && this.m_airT > 2.0 {
      cmd.holdAlt = false;
      cmd.vz = -0.3;
    };
    if auto.on {
      let vCruise: Float = MinF(Cast<Float>(s.autopilotSpeed) / 3.6, vmaxEff);
      let apResult: Int32 = auto.Step(dt, veh, m, this.m_flight, cmd, vCruise, restH, vs);
      if StrLen(auto.note) > 0 {
        this.Log(auto.note);
      };
      if apResult == 2 {
        this.StopAutopilot(auto.reason, true);
        cmd.vf = 0.0;
        cmd.vl = 0.0;
        cmd.yaw = 0.0;
        cmd.holdAlt = true;
        cmd.brakeBoost = false;
      };
    };
    // build 20: never onto a car, an NPC or a prop, also when V lands it: it waits 1 m above (V moves off it); the
    // autopilot's pin landing looks for another spot after 6 s
    if !this.m_isNH {
      if this.ObstacleGuard(dt, veh, m, restH, h, cmd, !auto.on) && auto.on && auto.Descending() && this.m_obHoldT > 6.0 {
        this.m_obHoldT = 0.0;
        this.ObstacleClear();
        auto.Respot();
        this.LogAlways("obstacle: autopilot looks for another spot at the pin");
      };
    };
    this.m_flight.Step(dt, cmd, vmaxEff);

    // watchdog: no resolved body or an uncontrolled spin for 2 s -> hand back to the game, never strand V
    if this.m_flight.unresolvedT > 2.0 || this.m_flight.tumbleT > 2.0 {
      let why: String = this.m_flight.unresolvedT > 2.0 ? "the physics body never resolved" : "the aircraft is spinning out of control";
      this.m_flight.Disengage();
      if this.m_isNH {
        this.m_flight.Release();
      };
      this.m_airborne = false;
      this.SetBlocked(false);
      this.m_hud.Message("Flight control lost: " + why + ". The aircraft is back on game physics.", 6.0);
      this.m_auto.Stop();
      this.Log("watchdog: " + why);
      return;
    };

    // fuel
    if !this.m_isNH {
      this.m_fuelL += LerpF(this.m_flight.powerFrac, m.burnHover, m.burnMax) / 60.0 * dt;
    };

    // touchdown
    let apDown: Bool = auto.Descending();
    let landed: Bool;
    if this.m_isNH {
      // the Night Hunter (hover tank on springs): the old test. The contact flag counts only near the ground (it
      // also fires on a wall or a roof edge); blocked descent: descend held, not sinking, close to the ground
      this.BlockedDescent(dt, (lift < -0.5 || apDown) && h < 3.0, veh.GetWorldPosition().Z);
      landed = (!auto.on || apDown) && (h < 0.3 || this.m_flight.IsOnGround() && h < 0.15 || this.m_blockT > 0.7);
    } else {
      // build 20: the charter at its resting height, or by gear contact (Touchdown)
      landed = this.Touchdown(dt, ((!auto.on || apDown) && !cmd.holdAlt) ? cmd.vz : 0.0, h, veh.GetWorldPosition().Z, this.RestKnown(m));
      this.TdTrace(dt, "pilot", veh, h, cmd.vz, cmd.holdAlt);
    };
    if this.m_airT > 1.0 && lift <= 0.05 && landed && this.m_flight.vzNow > -1.5 && this.m_flight.vzNow < 0.5 && AbsF(this.m_flight.vfNow) < 1.5 {
      if !this.m_isNH {
        this.LogAlways("touchdown: " + FloatToStringPrec(h, 2) + " m over the resting height " + FloatToStringPrec(restH, 2) + " m (" + this.TdWhy() + ", sinking " + FloatToStringPrec(-this.m_flight.vzNow, 2) + " m/s)");
      };
      this.ResetTouchdown();
      this.m_blockT = 0.0;
      this.Land(veh);
    };
  }

  // The pin the autopilot flies to: the tracked custom pin, else any marker V tracks on the map.
  private func TrackedPin(from: Vector4, out pos: Vector4, out kind: String) -> Bool {
    let ms: ref<MappinSystem> = GameInstance.GetMappinSystem(this.m_gi);
    let any: ref<IMappin>;
    let t: Int32 = 2;
    while t >= 0 {
      let pins: array<ref<IMappin>>;
      ms.GetMappins(IntEnum<gamemappinsMappinTargetType>(t), pins);
      for p in pins {
        if IsDefined(p) && p.IsPlayerTracked() {
          if Equals(p.GetVariant(), gamedataMappinVariant.CustomPositionVariant) {
            pos = p.GetWorldPosition();
            kind = "custom pin";
            return true;
          };
          // any other tracked marker only when it is somewhere else (not a marker on this aircraft or on V)
          if !IsDefined(any) && this.HDist(p.GetWorldPosition(), from) > 60.0 {
            any = p;
          };
        };
      };
      t -= 1;
    };
    let manual: ref<IMappin> = ms.GetMappin(ms.GetManuallyTrackedMappinID());
    if IsDefined(manual) {
      pos = manual.GetWorldPosition();
      if AbsF(pos.X) + AbsF(pos.Y) > 0.01 {
        kind = "manually tracked marker";
        return true;
      };
    };
    if IsDefined(any) {
      pos = any.GetWorldPosition();
      kind = "tracked marker, variant " + IntToString(EnumInt(any.GetVariant()));
      return AbsF(pos.X) + AbsF(pos.Y) > 0.01;
    };
    return false;
  }

  private func StartAutopilot(veh: ref<VehicleObject>) -> Void {
    let dest: Vector4;
    let kind: String;
    if !this.TrackedPin(veh.GetWorldPosition(), dest, kind) {
      this.m_hud.Message("Autopilot: place a pin on the map (or track a marker) first.", 5.0);
      this.Log("autopilot: no tracked pin");
      return;
    };
    if this.HDist(dest, veh.GetWorldPosition()) < 30.0 {
      this.m_hud.Message("Autopilot: the tracked pin is right here. Place a pin on the map.", 5.0);
      this.Log("autopilot: the pin (" + kind + ") is " + FloatToStringPrec(this.HDist(dest, veh.GetWorldPosition()), 0) + " m away, no flight");
      return;
    };
    if !this.m_airborne {
      this.TakeOff(veh);
      if !this.m_airborne {
        return;
      };
    };
    this.m_flight.UpdateAGL(0.0, true);
    this.m_auto.Start(dest, veh.GetWorldPosition(), this.m_flight);
    this.m_vSet = 0.0;
    this.m_hud.Message("Autopilot: flying to your map pin, " + this.Dist(this.m_auto.distLeft) + ". Hold " + (this.m_input.lastPad ? "D-pad up" : this.KeyLabel(this.m_settings.keyAutopilot)) + " again to switch it off.", 5.0);
    this.Log("autopilot on: " + FloatToStringPrec(this.m_auto.distLeft, 0) + " m to the pin (" + kind + ")");
  }

  // The radio list, the vehicle list or a menu is open (their navigation uses the stick, the D-pad and A / Cross).
  private func UiBusy() -> Bool {
    let bbs: ref<BlackboardSystem> = GameInstance.GetBlackboardSystem(this.m_gi);
    let ui: ref<IBlackboard> = bbs.Get(GetAllBlackboardDefs().UI_System);
    if IsDefined(ui) && ui.GetBool(GetAllBlackboardDefs().UI_System.IsInMenu) {
      return true;
    };
    let gd: ref<IBlackboard> = bbs.Get(GetAllBlackboardDefs().UIGameData);
    return IsDefined(gd) && (gd.GetBool(GetAllBlackboardDefs().UIGameData.Popup_Radio_IsShown) || gd.GetBool(GetAllBlackboardDefs().UIGameData.Popup_VehiclesManager_IsShown));
  }

  // hover = control came back because the autopilot gave up: stop and hold. Otherwise keep the current speed.
  private func StopAutopilot(msg: String, hover: Bool) -> Void {
    if !this.m_auto.on {
      return;
    };
    this.m_auto.Stop();
    this.m_vSet = hover ? 0.0 : MaxF(this.m_flight.vfNow, 0.0);
    this.m_input.tapsUp = 0;
    this.m_input.tapsDown = 0;
    this.m_hud.Message(msg, 5.0);
    this.Log("autopilot off: " + msg);
  }

  // Height over the ground while the radar altimeter reaches it (400 m), else above sea level.
  private func Alt() -> String {
    if this.m_flight.aglValid {
      return this.Height(this.m_flight.agl);
    };
    return this.Height(this.m_flight.posZ) + " ASL";
  }

  private func Dist(d: Float) -> String {
    if this.m_settings.metric {
      return d >= 1000.0 ? FloatToStringPrec(d / 1000.0, 1) + " km" : IntToString(RoundF(d)) + " m";
    };
    return FloatToStringPrec(d / 1609.3, 1) + " mi";
  }

  private func Approach(cur: Float, tgt: Float, step: Float) -> Float {
    if tgt > cur {
      return MinF(tgt, cur + step);
    };
    return MaxF(tgt, cur - step);
  }

  private func TakeOff(veh: ref<VehicleObject>) -> Void {
    if this.m_isNH && (Equals(this.m_state, AVFState.Arriving) || Equals(this.m_state, AVFState.Departing)) {
      this.m_hud.Message("Air traffic control: hold until your charter has landed or left.", 3.0);
      this.m_takeoffT = -2.0;
      return;
    };
    if this.m_hoverOn && !Equals(this.m_hoverID, veh.GetEntityID()) {
      // one flight controller for one aircraft
      if !this.m_hoverNH {
        this.m_hud.Message("Air traffic control: your charter is holding in the air. Bring it to you (double tap " + this.KeyLabel(this.m_settings.keyCall) + " on foot) or send it away (hold) first.", 5.0);
        this.m_takeoffT = -2.0;
        return;
      };
      this.EndHover(true, "another aircraft takes off");
    };
    if !this.m_flight.Bind(veh, this.m_pilotModel) {
      return;
    };
    if this.m_isNH {
      // after Bind: the radar altimeter measures the bound vehicle
      this.m_flight.UpdateAGL(0.0, true);
      this.m_nhRest = this.m_flight.aglValid ? ClampF(this.m_flight.agl, 0.0, 4.0) : 2.2;
    };
    this.m_flight.Engage();
    if !this.m_isNH {
      this.CloseDoor(veh);   // build 19: the door opened for boarding closes at take-off
      // build 18: a passenger-seat mount never switches the vehicle's systems on (only the driver mount does)
      veh.TurnVehicleOn(true);
      veh.TurnEngineOn(true);
      this.m_engineOffT = 0.0;
      this.m_thrustSent = -1.0;
    };
    this.m_airborne = true;
    this.m_airT = 0.0;
    this.m_takeoffT = 0.0;
    this.m_vSet = 0.0;
    this.SetBlocked(true);
    this.ShowHintsFor(2);
    this.Log("take-off " + this.m_pilotModel.name + (this.m_isNH ? " rest " + FloatToStringPrec(this.m_nhRest, 2) + " m" : ""));
  }

  private func Land(veh: ref<VehicleObject>) -> Void {
    if this.m_auto.on {
      this.m_auto.Stop();
      this.m_hud.Message("Autopilot: landed at your pin.", 4.0);
      this.Log("autopilot landed");
    };
    this.m_flight.Disengage();
    if this.m_isNH {
      this.m_flight.Release();
    };
    this.m_airborne = false;
    this.m_vSet = 0.0;
    this.SetBlocked(false);
    this.ShowHintsFor(1);
    if !this.m_isNH {
      this.m_restMeasureT = 1.5;
      this.m_tdAfterT = 3.0;
      this.m_tdAfterLogT = 0.0;
      // engine sound back to idle, engines shut down 3 s later (a parked AV is a car record: no wheels driving)
      this.Param(veh, n"v_av_panzer_thrust", 0.0);
      this.Param(veh, n"v_av_panzer_speed", 0.0);
      this.Param(veh, n"v_av_panzer_rotation_speed", 0.0);
      this.m_thrustSent = 0.0;
      this.m_speedSent = 0.0;
      this.m_rotSent = 0.0;
      this.m_engineOffT = 3.0;
    };
    this.Log("landed " + this.m_pilotModel.name + " after " + FloatToStringPrec(this.m_airT, 0) + " s");
  }

  // ---------------------------------------------------------------- HUD

  private func ShowHintsFor(key: Int32) -> Void {
    if this.m_hintKey != key {
      this.m_hintKey = key;
      this.m_hintUntil = this.Now() + 8.0;
    };
  }

  private func Speed(v: Float) -> String {
    return this.m_settings.metric ? IntToString(RoundF(v * 3.6)) + " km/h" : IntToString(RoundF(v * 2.237)) + " mph";
  }

  private func Height(h: Float) -> String {
    return this.m_settings.metric ? IntToString(RoundF(h)) + " m" : IntToString(RoundF(h * 3.281)) + " ft";
  }

  private func TickHud(dt: Float, now: Float) -> Void {
    this.m_hudT -= dt;
    if this.m_hudT > 0.0 {
      return;
    };
    this.m_hudT = 0.2;
    let s: ref<AVFSettings> = this.m_settings;
    if Equals(s.hints, AVFHints.Off) {
      this.m_hud.Hide();
      return;
    };
    let showKeys: Bool = Equals(s.hints, AVFHints.Always) || now < this.m_hintUntil;
    let data: String = "";
    let keys: String = "";
    let meter: String = "";
    let pad: Bool = this.m_input.lastPad;
    let veh: ref<VehicleObject> = this.m_pilotVeh;
    if IsDefined(veh) {
      let m: ref<AVFModel> = this.m_pilotModel;
      if this.m_airborne {
        let vsi: Float = this.m_flight.vzNow;
        data = this.Speed(AbsF(this.m_flight.vfNow)) + "  >  " + this.Speed(this.m_vSet) + "     ALT " + this.Alt() + "     V/S " + (vsi >= 0.0 ? "+" : "") + FloatToStringPrec(vsi, 1);
        if showKeys {
          if pad {
            keys = "RT / LT speed   |   left stick: turn, climb   |   hold A: hover (stick slides, triggers lift)   |   hold D-pad up: autopilot";
          } else {
            keys = this.KeyLabel(s.keyThrottleUp) + " / " + this.KeyLabel(s.keyThrottleDown) + " speed (tap = 5-10 km/h)   |   " + this.KeyLabel(s.keyTurnLeft) + " / " + this.KeyLabel(s.keyTurnRight) + " turn   |   " + this.KeyLabel(s.keyClimb) + " / " + this.KeyLabel(s.keyDescend) + " climb / descend   |   hold " + this.KeyLabel(s.keyHover) + ": hover   |   hold " + this.KeyLabel(s.keyAutopilot) + ": autopilot to the map pin";
          };
        };
        if this.m_auto.on {
          data = (this.m_auto.phase <= 1 ? "AUTOPILOT climbing   " : (this.m_auto.phase >= 3 ? "AUTOPILOT landing   " : "AUTOPILOT   ")) + this.Dist(this.m_auto.distLeft) + " to go   " + this.Speed(AbsF(this.m_flight.vfNow)) + "   ALT " + this.Alt();
          keys = "Hold " + (pad ? "D-pad up" : this.KeyLabel(s.keyAutopilot)) + ": autopilot off (the flight controls are locked)";
        };
      } else {
        data = m.name + "  -  landed";
        if showKeys {
          keys = pad ? "Left stick forward (hold): take off   |   hold D-pad up: autopilot   |   B: get out" : "Hold " + this.KeyLabel(s.keyClimb) + ": take off   |   hold " + this.KeyLabel(s.keyAutopilot) + ": autopilot   |   F: get out";
        };
      };
      if !this.m_isNH && this.p_open {
        meter = "Charter " + AVFSystem.Eddies(this.MeterCost()) + " eb   (" + this.Clock(this.m_rentS) + ", " + IntToString(RoundF(this.m_fuelL)) + " L)";
      };
      this.m_hud.Show(data, keys, meter);
      return;
    };
    // on foot
    let av: ref<VehicleObject>;
    let p: ref<PlayerPuppet>;
    switch this.m_state {
      case AVFState.EnRoute:
        meter = this.m_model.name + " inbound   ETA " + this.Clock(this.m_etaAt - now);
        break;
      case AVFState.Arriving:
        meter = this.m_model.name + " landing";
        break;
      case AVFState.Parked:
        av = this.AV();
        p = this.Player();
        if IsDefined(av) && IsDefined(p) && this.NearEntry(av, p) {
          data = "Board " + this.m_model.name + ": " + this.KeyLabel(s.keyBoard);
        };
        // build 19: double tap = come to me (from the air or the ground); while it comes, double tap = hold
        meter = "Charter " + AVFSystem.Eddies(this.MeterCost()) + " eb   (" + this.Clock(this.m_rentS) + ")   " + (this.m_hoverOn && !this.m_hoverNH ? (this.m_hoverLand ? "coming to you   stop it: double tap " + this.KeyLabel(s.keyCall) + "   " : "holding in the air   come to me: double tap " + this.KeyLabel(s.keyCall) + "   ") : "come to me: double tap " + this.KeyLabel(s.keyCall) + "   ") + "send away: hold " + this.CallKeyName();
        break;
      default:
        break;
    };
    this.m_hud.Show(data, "", meter);
  }

  // ---------------------------------------------------------------- engine sound

  private func Param(veh: ref<VehicleObject>, name: CName, v: Float) -> Void {
    let au: ref<AudioSystem> = GameInstance.GetAudioSystem(this.m_gi);
    au.Parameter(name, v, veh.GetEntityID(), n"vehicle_engine_emitter");
    au.Parameter(name, v, veh.GetEntityID());
  }

  private func TickAudio(dt: Float) -> Void {
    this.m_audioT -= dt;
    if this.m_audioT > 0.0 {
      return;
    };
    this.m_audioT = 0.25;
    let veh: ref<VehicleObject> = this.m_pilotVeh;
    if !IsDefined(veh) && this.m_hoverOn {
      veh = this.m_hoverVeh;
    };
    if !IsDefined(veh) {
      veh = this.AV();
    };
    if !IsDefined(veh) {
      return;
    };
    // volume: game parameter v_av_panzer_engine_suppresion (0 dB at -42, linear gain down to -21 dB at -35)
    let gain: Float = Cast<Float>(this.m_settings.engineVolume) / 100.0;
    let x: Float = ClampF(-42.0 + 7.0 * (1.014 - gain) / 0.925, -48.0, -35.0);
    if AbsF(x - this.m_volSent) > 0.01 {
      this.Param(veh, n"v_av_panzer_engine_suppresion", x);
      if this.m_settings.volumeGlobal {
        GameInstance.GetAudioSystem(this.m_gi).GlobalParameter(n"v_av_panzer_engine_suppresion", x);
      };
      this.m_volSent = x;
    };
    // engine character from the flight model, only while the controller flies (the tank model feeds it on the ground)
    if !this.m_flight.engaged || !Equals(this.m_flight.vehID, veh.GetEntityID()) {
      return;
    };
    let m: ref<AVFModel> = this.m_flight.model;
    let thrust: Float = ClampF(0.08 + 0.5 * this.m_flight.powerFrac, 0.0, 1.0);
    let spd: Float = ClampF(this.m_flight.vfNow / MaxF(m.vmax, 1.0), -0.6, 0.6);
    let rot: Float = ClampF(AbsF(this.m_flight.yawNow) / MaxF(m.yawRate, 0.1), 0.0, 1.0);
    if AbsF(thrust - this.m_thrustSent) > 0.02 {
      this.Param(veh, n"v_av_panzer_thrust", thrust);
      this.m_thrustSent = thrust;
    };
    if AbsF(spd - this.m_speedSent) > 0.02 {
      this.Param(veh, n"v_av_panzer_speed", spd);
      this.m_speedSent = spd;
    };
    if AbsF(rot - this.m_rotSent) > 0.02 {
      this.Param(veh, n"v_av_panzer_rotation_speed", rot);
      this.m_rotSent = rot;
    };
  }
}

// build 22: one follower aboard the charter
public class AVFCrew {
  public let npc: wref<ScriptedPuppet>;
  public let seat: CName;
  public let inCmd: ref<AIMountCommand>;      // the boarding order, kept so it can be cancelled
  public let outCmd: ref<AIUnmountCommand>;   // the order to get out, same
}
