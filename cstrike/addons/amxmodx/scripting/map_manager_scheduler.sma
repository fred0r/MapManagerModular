#include <amxmodx>
#include <amxmisc>
#include <map_manager>
#include <map_manager_nomination>
#include <map_manager_scheduler>

#tryinclude <reapi>
#if defined _reapi_included
    #if defined _reapi_gamedll_included
        #define MAPM_REAPI_ENABLED
    #endif
#endif

#if AMXX_VERSION_NUM < 183
#include <colorchat>
#endif

#define PLUGIN "Map Manager: Scheduler"
#define VERSION "0.2.4"
#define AUTHOR "Mistrick"

#pragma semicolon 1

#if !defined client_disconnected
#define client_disconnected client_disconnect
#endif

#define get_num(%0) mapm_sched_get_num(%0)
#define set_num(%0,%1) mapm_sched_set_num(%0,%1)
#define get_float(%0) mapm_sched_get_float(%0)
#define set_float(%0,%1) mapm_sched_set_float(%0,%1)
#define get_string(%0,%1,%2) mapm_sched_get_string(%0,%1,%2)

#define EVENT_SVC_INTERMISSION "30"

enum (+=100) {
    TASK_CHECKTIME,
    TASK_DELAYED_CHANGE,
    TASK_CHANGE_TO_DEFAULT,
    TASK_ROUND_END_SAFETY
};

enum {
    CHANGE_AFTER_VOTE,
    CHANGE_NEXT_ROUND,
    CHANGE_MAP_END
};

enum Forwards {
    MAP_EXTENDED,
    VOTE_SOON
};

enum Cvars {
    CHANGE_TYPE,
    TIMELEFT_TO_VOTE,
    ROUNDS_TO_VOTE,
    FRAGS_TO_VOTE,
    VOTE_IN_NEW_ROUND,
    VOTE_AT_ROUND_END,
    LAST_ROUND,
    FINAL_ROUND,
    SECOND_VOTE,
    SECOND_VOTE_PERCENT,
    CHANGE_TO_DEFAULT,
    DEFAULT_MAP,
    EXTENDED_TYPE,
    EXTENDED_MAX,
    EXTENDED_TIME,
    EXTENDED_ROUNDS,
    MAXROUNDS,
    WINLIMIT,
    TIMELIMIT,
    CHATTIME,
    FRAGLIMIT,
    FRAGSLEFT,
    NEXTMAP,
    EXTEND_MAP_IF_NO_VOTES,
    USE_EMPTYCYCLE,
    RTV_CHANGE_AFTER_VOTE,
    CLEANUP_MINUTES,
    CLEANUP_ROUNDS,
    CLEANUP_FRAGS
};

new g_pCvars[Cvars];
new g_hForwards[Forwards];

stock mapm_sched_get_num(Cvars:index)
{
    return g_pCvars[index] ? get_pcvar_num(g_pCvars[index]) : 0;
}
stock mapm_sched_set_num(Cvars:index, value)
{
    if(g_pCvars[index]) {
        set_pcvar_num(g_pCvars[index], value);
    }
}
stock Float:mapm_sched_get_float(Cvars:index)
{
    return g_pCvars[index] ? get_pcvar_float(g_pCvars[index]) : 0.0;
}
stock mapm_sched_set_float(Cvars:index, Float:value)
{
    if(g_pCvars[index]) {
        set_pcvar_float(g_pCvars[index], value);
    }
}
stock mapm_sched_get_string(Cvars:index, output[], len)
{
    if(!g_pCvars[index]) {
        if(len > 0) {
            output[0] = 0;
        }
        return 0;
    }
    return get_pcvar_string(g_pCvars[index], output, len);
}

new bool:g_bVoteInNewRound;
new bool:g_bVoteAtRoundEnd;
new bool:g_bRoundRestartHeld;
new bool:g_bRoundEndVoteSupported;
new bool:g_bRoundEndWarned;
new bool:g_bRoundEndCleanupActive;
new g_iTeamScore[2];
new Float:g_fOldTimeLimit;
new g_iExtendedNum;
new g_iVoteType;

new g_sSecondVoteMaps[2][MAPNAME_LENGTH];

new LastRoundState:g_eLastRoundState;
new IgnoreFlags:g_bIgnoreCheckStart;

new bool:g_bOneMapMode;
new bool:g_bEmptycycleWarned;

new g_sPrefix[48];
new g_sCurMap[MAPNAME_LENGTH];
new bool:g_bMapChangeScheduled;
new bool:g_bMapChangeGuard;
new g_sPrevMap[MAPNAME_LENGTH];
new g_sChangeMap[MAPNAME_LENGTH];
#if defined MAPM_REAPI_ENABLED
new HookChain:g_hRoundEndHook;
new HookChain:g_hThinkPreHook;
new HookChain:g_hThinkPostHook;
new HookChain:g_hGoToIntermissionHook;
new bool:g_bThinkLimitsSuspended;
new bool:g_bLimitGuardHooksEnabled;
new Float:g_fSuspendedFragLimit;
new Float:g_fSuspendedTimeLimit;
#endif

public plugin_init()
{
    register_plugin(PLUGIN, VERSION + VERSION_HASH, AUTHOR);

    g_pCvars[CHANGE_TYPE] = register_cvar("mapm_change_type", "1"); // 0 - after end vote, 1 - in round end, 2 - after end map
    g_pCvars[TIMELEFT_TO_VOTE] = register_cvar("mapm_timeleft_to_vote", "2"); // minutes
    g_pCvars[ROUNDS_TO_VOTE] = register_cvar("mapm_rounds_to_vote", "2"); // rounds
    g_pCvars[FRAGS_TO_VOTE] = register_cvar("mapm_frags_to_vote", "5"); // frags
    g_pCvars[VOTE_IN_NEW_ROUND] = register_cvar("mapm_vote_in_new_round", "0"); // 0 - disable, 1 - enable
    g_pCvars[VOTE_AT_ROUND_END] = register_cvar("mapm_vote_at_round_end", "0"); // 0 - disable, 1 - enable
    g_pCvars[LAST_ROUND] = register_cvar("mapm_last_round", "0"); // 0 - disable, 1 - enable
    g_pCvars[FINAL_ROUND] = register_cvar("mapm_final_round", "0"); // 0 - disable, 1 - enable

    g_pCvars[SECOND_VOTE] = register_cvar("mapm_second_vote", "0"); // 0 - disable, 1 - enable
    g_pCvars[SECOND_VOTE_PERCENT] = register_cvar("mapm_second_vote_percent", "50");

    g_pCvars[CHANGE_TO_DEFAULT] = register_cvar("mapm_change_to_default_map", "0"); // minutes, 0 - disable
    g_pCvars[DEFAULT_MAP] = register_cvar("mapm_default_map", "de_dust2");
    g_pCvars[USE_EMPTYCYCLE] = register_cvar("mapm_use_emptycycle", "0"); // 0 - disable, 1 - enable

    g_pCvars[EXTENDED_TYPE] = register_cvar("mapm_extended_type", "0"); // 0 - minutes, 1 - rounds
    g_pCvars[EXTENDED_MAX] = register_cvar("mapm_extended_map_max", "3");
    g_pCvars[EXTENDED_TIME] = register_cvar("mapm_extended_time", "15"); // minutes
    g_pCvars[EXTENDED_ROUNDS] = register_cvar("mapm_extended_rounds", "3"); // rounds
    g_pCvars[EXTEND_MAP_IF_NO_VOTES] = register_cvar("mapm_extend_map_if_no_votes", "0"); // 0 - disable, 1 - enable
    g_pCvars[RTV_CHANGE_AFTER_VOTE] = register_cvar("mapm_rtv_change_after_vote", "0"); // 0 - disable, 1 - enable
    g_pCvars[CLEANUP_MINUTES] = register_cvar("mapm_nom_cleanup_minutes", "0"); // minutes, 0 - disable
    g_pCvars[CLEANUP_ROUNDS] = register_cvar("mapm_nom_cleanup_rounds", "0"); // rounds, 0 - disable
    g_pCvars[CLEANUP_FRAGS] = register_cvar("mapm_nom_cleanup_frags", "0"); // frags, 0 - disable

    g_pCvars[MAXROUNDS] = get_cvar_pointer("mp_maxrounds");
    g_pCvars[WINLIMIT] = get_cvar_pointer("mp_winlimit");
    g_pCvars[TIMELIMIT] = get_cvar_pointer("mp_timelimit");
    g_pCvars[CHATTIME] = get_cvar_pointer("mp_chattime");
    g_pCvars[FRAGLIMIT] = get_cvar_pointer("mp_fraglimit");
    g_pCvars[FRAGSLEFT] = get_cvar_pointer("mp_fragsleft");

    g_pCvars[NEXTMAP] = register_cvar("amx_nextmap", "", FCVAR_SERVER|FCVAR_EXTDLL|FCVAR_SPONLY);

    g_hForwards[MAP_EXTENDED] = CreateMultiForward("mapm_scheduler_map_extended", ET_IGNORE, FP_CELL, FP_CELL);
    g_hForwards[VOTE_SOON] = CreateMultiForward("mapm_scheduler_vote_soon", ET_IGNORE);

#if defined MAPM_REAPI_ENABLED
    g_hRoundEndHook = RegisterHookChain(RG_RoundEnd, "event_round_end_reapi", .post = true);
    g_hThinkPreHook = RegisterHookChain(RG_CSGameRules_Think, "event_think_pre", .post = false);
    g_hThinkPostHook = RegisterHookChain(RG_CSGameRules_Think, "event_think_post", .post = true);
    g_hGoToIntermissionHook = RegisterHookChain(RG_CSGameRules_GoToIntermission, "event_goto_intermission_pre", .post = false);
    g_bRoundEndVoteSupported = (
        g_hRoundEndHook != INVALID_HOOKCHAIN
        && g_hThinkPreHook != INVALID_HOOKCHAIN
        && g_hThinkPostHook != INVALID_HOOKCHAIN
        && g_hGoToIntermissionHook != INVALID_HOOKCHAIN
    );

    if(g_hThinkPreHook != INVALID_HOOKCHAIN) {
        DisableHookChain(g_hThinkPreHook);
    }
    if(g_hThinkPostHook != INVALID_HOOKCHAIN) {
        DisableHookChain(g_hThinkPostHook);
    }
    if(g_hGoToIntermissionHook != INVALID_HOOKCHAIN) {
        DisableHookChain(g_hGoToIntermissionHook);
    }
#endif

    register_concmd("mapm_start_vote", "concmd_startvote", ADMIN_MAP);
    register_concmd("mapm_stop_vote", "concmd_stopvote", ADMIN_MAP);

    register_clcmd("votemap", "clcmd_votemap");

    if(g_pCvars[FRAGLIMIT]) {
        register_event("DeathMsg", "event_deathmsg", "a");
    }
    register_event("TeamScore", "event_teamscore", "a");
    register_event("HLTV", "event_newround", "a", "1=0", "2=0");
    // register_event("TextMsg", "event_restart", "a", "2=#Game_Commencing", "2=#Game_will_restart_in");
    register_event(EVENT_SVC_INTERMISSION, "event_intermission", "a");

    set_task(10.0, "task_checktime", TASK_CHECKTIME, .flags = "b");
}
public plugin_cfg()
{
    get_mapname(g_sCurMap, charsmax(g_sCurMap));
    mapm_get_prefix(g_sPrefix, charsmax(g_sPrefix));
}

sync_nextmap_from_emptycycle()
{
    if(!get_num(USE_EMPTYCYCLE)) {
        return;
    }

    if(get_float(CHANGE_TO_DEFAULT) > 0.0) {
        if(!g_bEmptycycleWarned) {
            g_bEmptycycleWarned = true;
            log_amx("[emptycycle]: ignored, mapm_change_to_default_map is enabled");
        }
        return;
    }

    new dir[256], path[256];
    get_configsdir(dir, charsmax(dir));

    new len = strlen(dir);
    if(len > 0 && dir[len - 1] == '/') {
        dir[--len] = 0;
    }

    format(path, charsmax(path), "%s/emptycycle.txt", dir);

    if(!file_exists(path)) {
        return;
    }

    new f = fopen(path, "rt");
    if(!f) {
        return;
    }

    new line[64], firstmap[MAPNAME_LENGTH], nextmap[MAPNAME_LENGTH], bool:found_current;

    while(!feof(f)) {
        fgets(f, line, charsmax(line));
        trim(line);

        if(!line[0] || line[0] == ';' || (line[0] == '/' && line[1] == '/')) {
            continue;
        }

        if(!firstmap[0]) {
            copy(firstmap, charsmax(firstmap), line);
        }

        if(!nextmap[0]) {
            copy(nextmap, charsmax(nextmap), line);
        }

        if(equali(line, g_sCurMap)) {
            found_current = true;
            nextmap[0] = 0;
            continue;
        }

        if(found_current) {
            copy(nextmap, charsmax(nextmap), line);
            break;
        }
    }

    fclose(f);

    if(found_current && !nextmap[0]) {
        copy(nextmap, charsmax(nextmap), firstmap);
    }

    if(nextmap[0] && is_map_valid(nextmap)) {
        set_pcvar_string(g_pCvars[NEXTMAP], nextmap);
        log_amx("[sync_nextmap]: emptycycle.txt nextmap set to %s", nextmap);
    }
}

public plugin_natives()
{
    register_library("map_manager_scheduler");

    set_module_filter("module_filter_handler");
    set_native_filter("native_filter_handler");

    register_native("map_scheduler_get_ignore_check", "native_get_ignore_check");
    register_native("map_scheduler_set_ignore_check", "native_set_ignore_check");
    register_native("map_scheduler_start_vote", "native_start_vote");
    register_native("map_scheduler_stop_vote", "native_stop_vote");
    register_native("map_scheduler_extend_map", "native_extend_map");
    register_native("is_vote_will_in_next_round", "native_vote_will_in_next_round");
    register_native("is_vote_at_round_end", "native_vote_at_round_end");
    register_native("get_last_round_state", "native_get_last_round_state");
    register_native("is_one_map_mode", "native_is_one_map_mode");
    register_native("map_scheduler_cleanup_window_active", "native_cleanup_window_active");
}
public module_filter_handler(const library[], LibType:type)
{
    if(equal(library, "map_manager_nomination")) {
        return PLUGIN_HANDLED;
    }
    return PLUGIN_CONTINUE;
}
public native_filter_handler(const native_func[], index, trap)
{
    if(equal(native_func, "map_nomination_set_ignore")) {
        return PLUGIN_HANDLED;
    }
    return PLUGIN_CONTINUE;
}
public native_get_ignore_check(plugin, params)
{
    return _:g_bIgnoreCheckStart;
}
public native_set_ignore_check(plugin, params)
{
    enum { arg_flags = 1 };
    g_bIgnoreCheckStart = IgnoreFlags:get_param(arg_flags);
}
public native_start_vote(plugin, params)
{
    if(g_bVoteInNewRound || g_bVoteAtRoundEnd || g_bRoundRestartHeld) {
        return 0;
    }

    if(g_bOneMapMode) {
        return 0;
    }

    enum { arg_type = 1 };
    planning_vote(get_param(arg_type));

    return 1;
}
public native_stop_vote(plugin, params)
{
    if(!is_vote_started()) {
        return 0;
    }

    stop_vote();

    return 1;
}
public native_extend_map(plugin, params)
{
    enum { arg_count = 1 };
    new count = get_param(arg_count);
    if(count < 1) return 0;

    new extended_max = get_num(EXTENDED_MAX);
    if(extended_max != -1 && g_iExtendedNum + count > extended_max) return 0;

    g_iExtendedNum += count;

    if(get_num(EXTENDED_TYPE) == EXTEND_ROUNDS) {
        new win_limit = get_num(WINLIMIT);
        new max_rounds = get_num(MAXROUNDS);
        if(win_limit > 0) set_num(WINLIMIT, win_limit + count * get_num(EXTENDED_ROUNDS));
        if(max_rounds > 0) set_num(MAXROUNDS, max_rounds + count * get_num(EXTENDED_ROUNDS));
    } else {
        set_float(TIMELIMIT, get_float(TIMELIMIT) + float(count * get_num(EXTENDED_TIME)));
    }
    return 1;
}
public native_vote_will_in_next_round(plugin, params)
{
    return g_bVoteInNewRound || g_bVoteAtRoundEnd || g_bRoundRestartHeld;
}
public native_vote_at_round_end(plugin, params)
{
    return g_bVoteAtRoundEnd || g_bRoundRestartHeld;
}
public native_get_last_round_state(plugin, params)
{
    return _:g_eLastRoundState;
}
public native_is_one_map_mode(plugin, params)
{
    return g_bOneMapMode;
}
public native_cleanup_window_active(plugin, params)
{
    return is_cleanup_window_active();
}
public plugin_end()
{
    remove_task(TASK_ROUND_END_SAFETY);
    if(g_bRoundRestartHeld) {
        release_round_restart(true);
    }
    restore_limits();
    if(g_fOldTimeLimit > 0.0) {
        set_float(TIMELIMIT, g_fOldTimeLimit);
    }
    if(g_hForwards[MAP_EXTENDED] != -1) {
        DestroyForward(g_hForwards[MAP_EXTENDED]);
    }
    if(g_hForwards[VOTE_SOON] != -1) {
        DestroyForward(g_hForwards[VOTE_SOON]);
    }
#if defined MAPM_REAPI_ENABLED
    if(g_bThinkLimitsSuspended) {
        if(g_fSuspendedFragLimit > 0.0) {
            set_float(FRAGLIMIT, g_fSuspendedFragLimit);
        }
        if(g_fSuspendedTimeLimit > 0.0) {
            set_float(TIMELIMIT, g_fSuspendedTimeLimit);
        }
        sync_limit_members();
        g_bThinkLimitsSuspended = false;
    }
    if(g_hRoundEndHook != INVALID_HOOKCHAIN) {
        DisableHookChain(g_hRoundEndHook);
    }
    if(g_hThinkPreHook != INVALID_HOOKCHAIN) {
        DisableHookChain(g_hThinkPreHook);
    }
    if(g_hThinkPostHook != INVALID_HOOKCHAIN) {
        DisableHookChain(g_hThinkPostHook);
    }
    if(g_hGoToIntermissionHook != INVALID_HOOKCHAIN) {
        DisableHookChain(g_hGoToIntermissionHook);
    }
    g_bLimitGuardHooksEnabled = false;
#endif
}
restore_limits()
{
    if(g_iExtendedNum) {
        if(get_num(EXTENDED_TYPE) == EXTEND_ROUNDS) {
            new win_limit = get_num(WINLIMIT);
            if(win_limit) {
                set_pcvar_num(g_pCvars[WINLIMIT], max(win_limit - g_iExtendedNum * get_num(EXTENDED_ROUNDS), 0));
            }
            new max_rounds = get_num(MAXROUNDS);
            if(max_rounds) {
                set_pcvar_num(g_pCvars[MAXROUNDS], max(max_rounds - g_iExtendedNum * get_num(EXTENDED_ROUNDS), 0));
            }
        } else {
            new Float:timelimit = get_float(TIMELIMIT);
            if(timelimit) {
                new Float:restored_value = timelimit - float(g_iExtendedNum * get_num(EXTENDED_TIME));
                set_float(TIMELIMIT, restored_value < 0.0 ? 0.0 : restored_value);
            }
        }
        g_iExtendedNum = 0;
    }
}
public concmd_startvote(id, level, cid)
{
    if(!cmd_access(id, level, cid, 1)) {
        return PLUGIN_HANDLED;
    }

    if(g_bVoteInNewRound || g_bVoteAtRoundEnd || g_bRoundRestartHeld) {
        return PLUGIN_HANDLED;
    }

    if(g_bOneMapMode) {
        return PLUGIN_HANDLED;
    }

    new name[32]; get_user_name(id, name, charsmax(name));
    log_amx("%s started vote", id ? name : "Server");
    
    planning_vote(VOTE_BY_CMD);

    return PLUGIN_HANDLED;
}
public concmd_stopvote(id, level, cid)
{
    if(!is_vote_started()) {
        return PLUGIN_HANDLED;
    }

    if(!cmd_access(id, level, cid, 1)) {
        return PLUGIN_HANDLED;
    }

    new name[32]; get_user_name(id, name, charsmax(name));
    log_amx("%s stopped vote", id ? name : "Server");
    
    stop_vote();

    return PLUGIN_HANDLED;
}
stop_vote()
{
    mapm_stop_vote();

    if(mapm_get_vote_type() == VOTE_BY_SCHEDULER_SECOND) {
        map_nomination_set_ignore(false);
    }

    cancel_pending_round_vote();
}
cancel_pending_round_vote()
{
    new bool:had_pending = false;

    if(g_bVoteInNewRound) {
        g_bVoteInNewRound = false;
        had_pending = true;
    }

    if(g_bVoteAtRoundEnd) {
        g_bVoteAtRoundEnd = false;
        g_bRoundEndCleanupActive = false;
        had_pending = true;
    }

    if(g_bRoundRestartHeld) {
        release_round_restart(true);
        had_pending = true;
    }

    if(had_pending && g_fOldTimeLimit > 0.0) {
        set_float(TIMELIMIT, g_fOldTimeLimit);
        g_fOldTimeLimit = 0.0;
    }

    update_limit_guard_hooks();
}
public clcmd_votemap()
{
    // Block default vote
    return PLUGIN_HANDLED;
}
public client_putinserver(id)
{
    if(!is_user_bot(id) && !is_user_hltv(id)) {
        remove_task(TASK_CHANGE_TO_DEFAULT);
        if(!g_bMapChangeScheduled && !task_exists(TASK_DELAYED_CHANGE)) {
            set_pcvar_string(g_pCvars[NEXTMAP], "[not yet voted on]");
        }
    }
}
public client_disconnected(id)
{
    if(!get_players_num()) {
        new Float:change_time = get_float(CHANGE_TO_DEFAULT);
        if(change_time > 0.0) {
            set_task(change_time * 60, "task_change_to_default", TASK_CHANGE_TO_DEFAULT);
        }
        sync_nextmap_from_emptycycle();
    }
}
public task_change_to_default()
{
    if(get_players_num()) {
        return;
    }

    new default_map[MAPNAME_LENGTH];
    if(!get_default_map(default_map, charsmax(default_map))) {
        return;
    }

    log_amx("map changed to default[%s]", default_map);
    set_pcvar_string(g_pCvars[NEXTMAP], default_map);
    copy(g_sChangeMap, charsmax(g_sChangeMap), default_map);
    g_bMapChangeScheduled = true;
    perform_intermission_change();
}
bool:get_default_map(output[], len)
{
    new list[256]; get_string(DEFAULT_MAP, list, charsmax(list));
    new rest[256]; copy(rest, charsmax(rest), list);
    new token[MAPNAME_LENGTH];

    new Array:valid = ArrayCreate(MAPNAME_LENGTH, 1);

    while(rest[0]) {
        strtok(rest, token, charsmax(token), rest, charsmax(rest), ' ');
        trim(token);

        if(!token[0] || !valid_map(token)) {
            continue;
        }
        ArrayPushString(valid, token);
    }

    new count = ArraySize(valid);
    if(!count) {
        ArrayDestroy(valid);
        return false;
    }

    new current[MAPNAME_LENGTH]; get_mapname(current, charsmax(current));
    new map[MAPNAME_LENGTH], next = 0;

    for(new i; i < count; i++) {
        ArrayGetString(valid, i, map, charsmax(map));
        if(equali(map, current)) {
            next = (i + 1) % count;
            break;
        }
    }

    ArrayGetString(valid, next, output, len);
    ArrayDestroy(valid);
    return true;
}
public task_checktime()
{
    if(is_vote_started() || is_vote_finished()) {
        return 0;
    }

    run_cleanup_if_active();

    if(g_bVoteAtRoundEnd || g_bRoundRestartHeld) {
        return 0;
    }

    if(get_float(TIMELIMIT) <= 0.0) {
        return 0;
    }

    if(g_bIgnoreCheckStart & IGNORE_TIMER_CHECK) {
        return 0;
    }

    if(g_bOneMapMode) {
        return 0;
    }

    new Float:time_to_vote = get_float(TIMELEFT_TO_VOTE);
    
    new timeleft = get_timeleft();
    if(timeleft <= floatround(time_to_vote * 60.0) && get_players_num()) {
        log_amx("[checktime]: start vote, timeleft %d", timeleft);
        
        planning_vote(VOTE_BY_SCHEDULER);
    }
    
    return 0;
}
bool:is_cleanup_window_active()
{
    if(g_bOneMapMode || is_vote_started() || is_vote_finished() || !get_players_num()) {
        return false;
    }

    if(g_bVoteAtRoundEnd && g_bRoundEndCleanupActive) {
        return true;
    }

    if(!(g_bIgnoreCheckStart & IGNORE_TIMER_CHECK)) {
        new cleanup_minutes = get_num(CLEANUP_MINUTES);
        if(cleanup_minutes > 0 && get_float(TIMELIMIT) > 0.0) {
            new Float:trigger_time = (get_float(TIMELEFT_TO_VOTE) + float(cleanup_minutes)) * 60.0;
            if(float(get_timeleft()) <= trigger_time) {
                return true;
            }
        }
    }

    if(!(g_bIgnoreCheckStart & IGNORE_ROUND_CHECK)) {
        new cleanup_rounds = get_num(CLEANUP_ROUNDS);
        if(cleanup_rounds > 0) {
            new lead_rounds = max(get_num(ROUNDS_TO_VOTE), 0) + cleanup_rounds;

            new max_rounds = get_num(MAXROUNDS);
            new total_rounds = g_iTeamScore[0] + g_iTeamScore[1];
            if(max_rounds > 0 && max_rounds - total_rounds <= lead_rounds) {
                return true;
            }

            new win_limit = get_num(WINLIMIT);
            new max_score = max(g_iTeamScore[0], g_iTeamScore[1]);
            if(win_limit > 0 && win_limit - max_score <= lead_rounds) {
                return true;
            }
        }
    }

    if(!(g_bIgnoreCheckStart & IGNORE_FRAGS_CHECK)) {
        new cleanup_frags = get_num(CLEANUP_FRAGS);
        if(cleanup_frags > 0 && get_num(FRAGLIMIT) > 0) {
            if(get_num(FRAGSLEFT) <= get_num(FRAGS_TO_VOTE) + cleanup_frags) {
                return true;
            }
        }
    }

    return false;
}
run_cleanup_if_active()
{
    if(!is_cleanup_window_active()) {
        return;
    }

    new ret;
    ExecuteForward(g_hForwards[VOTE_SOON], ret);
}
#if defined MAPM_REAPI_ENABLED
public event_round_end_reapi(WinStatus:status, ScenarioEventEndRound:event, Float:tmDelay)
{
    if(event == ROUND_GAME_RESTART || event == ROUND_GAME_COMMENCE) {
        return;
    }

    start_pending_round_end_vote();
}
#endif
#if defined MAPM_REAPI_ENABLED
bool:is_limit_guard_active()
{
    return g_bVoteAtRoundEnd || g_bRoundRestartHeld || g_bMapChangeGuard || task_exists(TASK_DELAYED_CHANGE)
        || (g_bMapChangeScheduled && g_eLastRoundState != LRS_Not);
}
#endif
sync_limit_members()
{
#if defined MAPM_REAPI_ENABLED
    set_member_game(m_iMaxRounds, max(floatround(get_float(MAXROUNDS)), 0));
    set_member_game(m_iMaxRoundsWon, max(floatround(get_float(WINLIMIT)), 0));
#endif
}
update_limit_guard_hooks()
{
#if defined MAPM_REAPI_ENABLED
    if(!g_bRoundEndVoteSupported) {
        return;
    }

    new bool:active = is_limit_guard_active();
    if(active == g_bLimitGuardHooksEnabled) {
        return;
    }

    g_bLimitGuardHooksEnabled = active;

    if(active) {
        EnableHookChain(g_hThinkPreHook);
        EnableHookChain(g_hThinkPostHook);
        EnableHookChain(g_hGoToIntermissionHook);
    } else {
        DisableHookChain(g_hThinkPreHook);
        DisableHookChain(g_hThinkPostHook);
        DisableHookChain(g_hGoToIntermissionHook);
    }
#endif
}
perform_intermission_change()
{
    g_bMapChangeGuard = true;
    update_limit_guard_hooks();
    intermission();
}
#if defined MAPM_REAPI_ENABLED
public event_think_pre()
{
    if(!is_limit_guard_active()) {
        return HC_CONTINUE;
    }

    g_bThinkLimitsSuspended = true;

    g_fSuspendedFragLimit = get_float(FRAGLIMIT);
    if(g_fSuspendedFragLimit > 0.0) {
        set_float(FRAGLIMIT, 0.0);
    }

    g_fSuspendedTimeLimit = get_float(TIMELIMIT);
    if(g_fSuspendedTimeLimit > 0.0) {
        set_float(TIMELIMIT, 0.0);
    }

    set_member_game(m_iMaxRounds, 0);
    set_member_game(m_iMaxRoundsWon, 0);

    return HC_CONTINUE;
}
public event_think_post()
{
    if(!g_bThinkLimitsSuspended) {
        return;
    }

    g_bThinkLimitsSuspended = false;

    if(g_fSuspendedFragLimit > 0.0) {
        set_float(FRAGLIMIT, g_fSuspendedFragLimit);
    }

    if(g_fSuspendedTimeLimit > 0.0) {
        set_float(TIMELIMIT, g_fSuspendedTimeLimit);
    }

    sync_limit_members();
}
public event_goto_intermission_pre()
{
    if(is_limit_guard_active()) {
        return HC_SUPERCEDE;
    }

    return HC_CONTINUE;
}
#endif
start_pending_round_end_vote()
{
    if(!g_bVoteAtRoundEnd || g_bRoundRestartHeld || is_vote_started() || is_vote_finished()) {
        return;
    }

    new bool:cleanup_active = g_bRoundEndCleanupActive;

    g_bVoteAtRoundEnd = false;
    g_bRoundEndCleanupActive = false;
    hold_round_restart();

    if(cleanup_active) {
        new ret;
        ExecuteForward(g_hForwards[VOTE_SOON], ret);
    }

    mapm_start_vote(g_iVoteType);

    if(!is_vote_started()) {
        if(g_fOldTimeLimit > 0.0) {
            set_float(TIMELIMIT, g_fOldTimeLimit);
            g_fOldTimeLimit = 0.0;
        }
        release_round_restart(true);
    }
}
hold_round_restart()
{
    new Float:vote_cycle = get_cvar_float("mapm_prepare_time") + get_cvar_float("mapm_vote_time");
    if(get_num(SECOND_VOTE)) {
        vote_cycle *= 2.0;
    }

    new Float:hold_time = vote_cycle + 15.0;
    if(hold_time < 15.0) {
        hold_time = 15.0;
    }

#if defined MAPM_REAPI_ENABLED
    set_member_game(m_flRestartRoundTime, get_gametime() + hold_time);
#endif

    g_bRoundRestartHeld = true;
    set_task(hold_time, "task_round_end_safety", TASK_ROUND_END_SAFETY);
    update_limit_guard_hooks();
}
release_round_restart(bool:restart_now)
{
    if(!g_bRoundRestartHeld) {
        return;
    }

    g_bRoundRestartHeld = false;
    remove_task(TASK_ROUND_END_SAFETY);

#if defined MAPM_REAPI_ENABLED
    new Float:restart_time = 0.0;
    if(restart_now) {
        restart_time = get_gametime();
    }
    set_member_game(m_flRestartRoundTime, restart_time);
#endif

    update_limit_guard_hooks();
}
public task_round_end_safety()
{
    if(!g_bRoundRestartHeld) {
        return;
    }

    log_amx("[round_end_vote]: safety timeout, releasing round restart");

    if(is_vote_started()) {
        mapm_stop_vote();
    }

    if(g_bRoundRestartHeld) {
        cancel_pending_round_vote();
    }
}
bool:defer_vote_to_round_end(type)
{
    if(!get_num(VOTE_AT_ROUND_END)) {
        return false;
    }

    if(!g_bRoundEndVoteSupported) {
        if(!g_bRoundEndWarned) {
            g_bRoundEndWarned = true;
            log_amx("WARNING: mapm_vote_at_round_end requires ReAPI / ReGameDLL; feature disabled.");
        }
        return false;
    }

    if(g_bVoteInNewRound || g_bVoteAtRoundEnd) {
        return true;
    }

    g_bRoundEndCleanupActive = is_cleanup_window_active();

    g_iVoteType = type;
    g_bVoteAtRoundEnd = true;
    g_fOldTimeLimit = get_float(TIMELIMIT);
    if(g_fOldTimeLimit > 0.0) {
        set_float(TIMELIMIT, 0.0);
    }

    client_print_color(0, print_team_default, "%s^1 %L", g_sPrefix, LANG_PLAYER, "MAPM_VOTE_WILL_BEGIN_ROUND_END");
    log_amx("[planning_vote]: vote at round end.");
    update_limit_guard_hooks();
    return true;
}
start_regular_vote()
{
    if(g_bVoteAtRoundEnd || g_bRoundRestartHeld) {
        return;
    }

    if(!defer_vote_to_round_end(VOTE_BY_SCHEDULER)) {
        mapm_start_vote(VOTE_BY_SCHEDULER);
    }
}
public event_deathmsg()
{
    if(g_bIgnoreCheckStart & IGNORE_FRAGS_CHECK) {
        return 0;
    }

    if(g_bOneMapMode) {
        return 0;
    }

    if(is_vote_started() || is_vote_finished()) {
        return 0;
    }

    if(get_num(FRAGLIMIT)) {
        run_cleanup_if_active();
        if(get_num(FRAGSLEFT) <= get_num(FRAGS_TO_VOTE)) {
            log_amx("[deathmsg]: start vote, fragsleft %d", get_num(FRAGSLEFT));
            planning_vote(VOTE_BY_SCHEDULER);
        }
    }

    return 0;
}
public event_teamscore()
{
    new team[2]; read_data(1, team, charsmax(team));
    g_iTeamScore[(team[0] == 'C') ? 0 : 1] = read_data(2);
}
public event_newround()
{
    if(is_vote_finished() && g_eLastRoundState) {
        if(g_eLastRoundState == LRS_Last && g_iTeamScore[0] == g_iTeamScore[1] && get_num(FINAL_ROUND)) {
            g_eLastRoundState = LRS_Final;
            client_print_color(0, print_team_default, "%s^1 %L", g_sPrefix, LANG_PLAYER, "MAPM_FINAL_ROUND");
        } else {
            new nextmap[MAPNAME_LENGTH]; get_string(NEXTMAP, nextmap, charsmax(nextmap));
            client_print_color(0, print_team_default, "%s^1 %L %s^1.", g_sPrefix, LANG_PLAYER, "MAPM_NEXTMAP", nextmap);
            perform_intermission_change();
            return 0;
        }
    }

    if(g_bVoteInNewRound && !is_vote_started() && !is_vote_finished()) {
        run_cleanup_if_active();
        if(!g_bOneMapMode && mapm_start_vote(g_iVoteType)) {
            return 0;
        }

        cancel_pending_round_vote();
        return 0;
    }

    if(g_bIgnoreCheckStart & IGNORE_ROUND_CHECK) {
        return 0;
    }

    if(g_bOneMapMode) {
        return 0;
    }

    run_cleanup_if_active();

    new rounds_to_vote = max(get_num(ROUNDS_TO_VOTE), 0);
    new max_rounds = get_num(MAXROUNDS);
    new total_rounds = g_iTeamScore[0] + g_iTeamScore[1];
    if(!is_vote_finished() && !is_vote_started() && max_rounds > 0 && max_rounds - total_rounds <= rounds_to_vote) {
        log_amx("[newround]: start vote, maxrounds %d [%d]", max_rounds, total_rounds);
        start_regular_vote();
    }

    new win_limit = get_num(WINLIMIT);
    new max_score = max(g_iTeamScore[0], g_iTeamScore[1]);
    if(!is_vote_finished() && !is_vote_started() && win_limit > 0 && win_limit - max_score <= rounds_to_vote) {
        log_amx("[newround]: start vote, winlimit %d [CT: %d, T: %d]", win_limit, g_iTeamScore[0], g_iTeamScore[1]);
        start_regular_vote();
    }

    return 0;
}
/*
public event_restart()
{
    if(get_num(RESTORE_MAP_LIMITS)) {
        restore_limits();
    }
}
*/
public event_intermission()
{
    if(!g_bMapChangeScheduled) {
        return;
    }
    g_bMapChangeScheduled = false;

    if(!is_map_valid(g_sChangeMap)) {
        new nextmap[MAPNAME_LENGTH]; get_string(NEXTMAP, nextmap, charsmax(nextmap));
        if(!is_map_valid(nextmap)) {
            sync_nextmap_from_emptycycle();
            get_string(NEXTMAP, nextmap, charsmax(nextmap));
        }
        if(!is_map_valid(nextmap)) {
            g_bMapChangeGuard = false;
            update_limit_guard_hooks();
            return;
        }
        copy(g_sChangeMap, charsmax(g_sChangeMap), nextmap);
    }

    remove_task(TASK_DELAYED_CHANGE);
    new Float:chattime = get_float(CHATTIME);
    set_float(CHATTIME, chattime + 1.0);
    set_task(chattime, "delayed_change", TASK_DELAYED_CHANGE);
}
public delayed_change()
{
    new nextmap[MAPNAME_LENGTH]; copy(nextmap, charsmax(nextmap), g_sChangeMap);
    if(!is_map_valid(nextmap)) {
        get_string(NEXTMAP, nextmap, charsmax(nextmap));
        if(!is_map_valid(nextmap)) {
            g_bMapChangeGuard = false;
            update_limit_guard_hooks();
            return;
        }
    }
    set_float(CHATTIME, get_float(CHATTIME) - 1.0);
    engine_changelevel(nextmap);
}
planning_vote(type)
{
    if(g_bVoteInNewRound || g_bVoteAtRoundEnd || g_bRoundRestartHeld) {
        return;
    }

    if(defer_vote_to_round_end(type)) {
        return;
    }

    g_iVoteType = type;
    if(get_num(VOTE_IN_NEW_ROUND)) {
        g_bVoteInNewRound = true;

        g_fOldTimeLimit = get_float(TIMELIMIT);
        if(g_fOldTimeLimit > 0.0) {
            set_float(TIMELIMIT, 0.0);
        }

        client_print_color(0, print_team_default, "%s^1 %L", g_sPrefix, LANG_PLAYER, "MAPM_VOTE_WILL_BEGIN");
        log_amx("[planning_vote]: vote in new round.");
    } else {
        mapm_start_vote(type);
    }
}
public mapm_maplist_loaded(Array:maplist, const nextmap[])
{
    new curmap[MAPNAME_LENGTH];
    get_mapname(curmap, charsmax(curmap));

    if(!equali(curmap, g_sPrevMap)) {
        copy(g_sPrevMap, charsmax(g_sPrevMap), curmap);
        copy(g_sCurMap, charsmax(g_sCurMap), curmap);

        mapm_set_vote_finished(false);
        g_eLastRoundState = LRS_Not;
        g_bMapChangeScheduled = false;
        g_sChangeMap[0] = 0;
        g_bVoteInNewRound = false;
        g_bVoteAtRoundEnd = false;
        g_bRoundRestartHeld = false;
        g_bRoundEndCleanupActive = false;
        g_bMapChangeGuard = false;
        remove_task(TASK_DELAYED_CHANGE);
        remove_task(TASK_ROUND_END_SAFETY);
        update_limit_guard_hooks();

        if(g_fOldTimeLimit > 0.0) {
            set_float(TIMELIMIT, g_fOldTimeLimit);
            g_fOldTimeLimit = 0.0;
        }

        if(get_players_num() == 0) {
            sync_nextmap_from_emptycycle();
        } else {
            set_pcvar_string(g_pCvars[NEXTMAP], "[not yet voted on]");
        }
    }

    if(ArraySize(maplist) == 1) {
        new map_info[MapStruct];
        ArrayGetArray(maplist, 0, map_info);
        if(equali(g_sCurMap, map_info[Map])) {
            g_bOneMapMode = true;
        }
    } else {
        g_bOneMapMode = false;
    }
}
bool:can_extend()
{
    new extended_max = get_num(EXTENDED_MAX);
    return (extended_max == -1 || g_iExtendedNum < extended_max);
}

public mapm_can_be_extended(type)
{
    if(type == VOTE_BY_SCHEDULER_SECOND) {
        return EXTEND_BLOCKED;
    }

    return can_extend() ? EXTEND_ALLOWED : EXTEND_BLOCKED;
}
public mapm_prepare_votelist(type)
{
    if(type != VOTE_BY_SCHEDULER_SECOND) {
        return;
    }
    
    for(new i; i < sizeof(g_sSecondVoteMaps); i++) {
        mapm_push_map_to_votelist(g_sSecondVoteMaps[i], PUSH_BY_SECOND_VOTE, CHECK_IGNORE_MAP_ALLOWED);
    }
    mapm_set_votelist_max_items(2);
}
public mapm_analysis_of_results(type, total_votes)
{
    if(type == VOTE_BY_SCHEDULER_SECOND || !get_num(SECOND_VOTE)) {
        return ALLOW_VOTE;
    }

    if(get_players_num() == 0) {
        return ALLOW_VOTE;
    }

    new max_items = mapm_get_count_maps_in_vote();

    if(max_items <= 2) {
        return ALLOW_VOTE;
    }

    new first, second, max_votes_first, max_votes_second;
    new map[MAPNAME_LENGTH], votes;

    for(new i, temp_votes, temp_index; i < max_items; i++) {
        votes = mapm_get_voteitem_info(i, map, charsmax(map));
        if(votes >= max_votes_first) {
            temp_votes = max_votes_first;
            temp_index = first;
            max_votes_first = votes;
            first = i;

            if(temp_votes > max_votes_second) {
                max_votes_second = temp_votes;
                second = temp_index;
            }
        } else if(votes >= max_votes_second) {
            max_votes_second = votes;
            second = i;
        }
    }

    new percent = total_votes ? floatround(max_votes_first * 100.0 / total_votes) : 0;

    if(percent >= get_num(SECOND_VOTE_PERCENT)) {
        return ALLOW_VOTE;
    }

    mapm_get_voteitem_info(first, g_sSecondVoteMaps[0], charsmax(g_sSecondVoteMaps[]));
    mapm_get_voteitem_info(second, g_sSecondVoteMaps[1], charsmax(g_sSecondVoteMaps[]));

    log_amx("[analysis]: second vote started. (%s, %s)", g_sSecondVoteMaps[0], g_sSecondVoteMaps[1]);

    client_print_color(0, print_team_default, "%s^1 %L", g_sPrefix, LANG_PLAYER, "MAPM_SECOND_VOTE");
    map_nomination_set_ignore(true);
    mapm_start_vote(VOTE_BY_SCHEDULER_SECOND);

    return ABORT_VOTE;
}
public mapm_vote_canceled(type)
{
    if(type == VOTE_BY_SCHEDULER_SECOND) {
        map_nomination_set_ignore(false);
    }

    cancel_pending_round_vote();
}
public mapm_vote_finished(const map[], type, total_votes)
{
    if(type == VOTE_BY_SCHEDULER_SECOND) {
        map_nomination_set_ignore(false);
    }
    if(g_fOldTimeLimit > 0.0) {
        set_float(TIMELIMIT, g_fOldTimeLimit);
        g_fOldTimeLimit = 0.0;
    }
    g_bVoteInNewRound = false;
    g_bVoteAtRoundEnd = false;
    g_bRoundEndCleanupActive = false;

    new extend_map_no_votes = get_num(EXTEND_MAP_IF_NO_VOTES);

    new bool:can_be_extend = bool:((equali(map, g_sCurMap) && can_extend()) || (!total_votes && extend_map_no_votes && can_extend()));

    // map extended
    if(can_be_extend) {
        g_iExtendedNum++;

        new win_limit = get_num(WINLIMIT);
        new max_rounds = get_num(MAXROUNDS);
        new num, lang[32];

        if(get_num(EXTENDED_TYPE) == EXTEND_ROUNDS && (win_limit || max_rounds)) {
            num = get_num(EXTENDED_ROUNDS);
            lang = "MAPM_ROUNDS";

            if(win_limit > 0) {
                set_num(WINLIMIT, win_limit + num);
            }
            if(max_rounds > 0) {
                set_num(MAXROUNDS, max_rounds + num);
            }
            sync_limit_members();
        } else {
            num = get_num(EXTENDED_TIME);
            lang = "MAPM_MINUTES";
            set_float(TIMELIMIT, get_float(TIMELIMIT) + float(num));
        }

        if(!total_votes && extend_map_no_votes) {
            client_print_color(0, print_team_default, "%s^1 %L %L %L.", g_sPrefix, LANG_PLAYER, "MAPM_NOBODY_VOTE", LANG_PLAYER, "MAPM_MAP_EXTEND", num, LANG_PLAYER, lang);
        }
        else {
            client_print_color(0, print_team_default, "%s^1 %L %L.", g_sPrefix, LANG_PLAYER, "MAPM_MAP_EXTEND", num, LANG_PLAYER, lang);
        }

        mapm_set_vote_finished(false);
        release_round_restart(true);

        log_amx("[vote_finished]: map extended[%d].", g_iExtendedNum);

        new ret;
        ExecuteForward(g_hForwards[MAP_EXTENDED], ret, type, g_iExtendedNum);

        return 0;
    }

    // change map
    if(!total_votes) {
        client_print_color(0, print_team_default, "%s^1 %L %L", g_sPrefix, LANG_PLAYER, "MAPM_NOBODY_VOTE", LANG_PLAYER, "MAPM_NEXTMAP_BY_VOTE", map);
    } else {
        client_print_color(0, print_team_default, "%s^1 %L %s^1.", g_sPrefix, LANG_PLAYER, "MAPM_NEXTMAP", map);
    }

    set_pcvar_string(g_pCvars[NEXTMAP], map);
    copy(g_sChangeMap, charsmax(g_sChangeMap), map);
    g_bMapChangeScheduled = true;

    log_amx("[vote_finished]: nextmap is %s.", map);

    if(type == VOTE_BY_RTV && get_num(CHANGE_TYPE) && get_num(RTV_CHANGE_AFTER_VOTE)) {
        client_print_color(0, print_team_default, "%s^1 %L^1 %L.", g_sPrefix, LANG_PLAYER, "MAPM_MAP_CHANGE", get_num(CHATTIME), LANG_PLAYER, "MAPM_SECONDS");
        perform_intermission_change();
        release_round_restart(false);
    } else if(get_num(LAST_ROUND)) {
        // What if timelimit 0?
        g_fOldTimeLimit = get_float(TIMELIMIT);
        set_float(TIMELIMIT, 0.0);
        g_eLastRoundState = LRS_Last;

        client_print_color(0, print_team_default, "%s^1 %L", g_sPrefix, LANG_PLAYER, "MAPM_LASTROUND");
        
        log_amx("[vote_finished]: last round - saved timelimit is %f", g_fOldTimeLimit);
    } else if(get_num(CHANGE_TYPE) == CHANGE_AFTER_VOTE) {
        client_print_color(0, print_team_default, "%s^1 %L^1 %L.", g_sPrefix, LANG_PLAYER, "MAPM_MAP_CHANGE", get_num(CHATTIME), LANG_PLAYER, "MAPM_SECONDS");
        perform_intermission_change();
        release_round_restart(false);
    } else if(get_num(CHANGE_TYPE) == CHANGE_NEXT_ROUND) {
        g_fOldTimeLimit = get_float(TIMELIMIT);
        set_float(TIMELIMIT, 0.0);
        g_eLastRoundState = LRS_Last;

        client_print_color(0, print_team_default, "%s^1 %L", g_sPrefix, LANG_PLAYER, "MAPM_MAP_CHANGE_NEXTROUND");
    }

    release_round_restart(true);
    update_limit_guard_hooks();

    return 0;
}
