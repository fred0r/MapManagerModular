#include <amxmodx>
#include <map_manager>
#include <map_manager_blocklist>
#include <map_manager_adv_lists>
#include <map_manager_scheduler>

#if AMXX_VERSION_NUM < 183
#include <colorchat>
#endif

#define PLUGIN "Map Manager: Nomination"
#define VERSION "0.3.8"
#define AUTHOR "Mistrick"

#pragma semicolon 1

#define get_num(%0) get_pcvar_num(g_pCvars[%0])

#if !defined client_disconnected
#define client_disconnected client_disconnect
#endif

new const SETTINGS_FILE[] = "map_manager_settings.ini";

enum {
    NOMINATION_FAIL,
    NOMINATION_SUCCESS,
    NOMINATION_REMOVED
};

enum {
    TYPE_STANDART,
    TYPE_FIXED
};

enum Cvars {
    TYPE,
    MAPS_IN_VOTE,
    MAPS_PER_PLAYER,
    DONT_CLOSE_MENU,
    DENOMINATE_TIME,
    RANDOM_SORT,
    REMOVE_MAPS,
    SHOW_LISTS,
    RETURN_TO_LIST,
    FAST_NOMINATION,
    FILTER_BY_PLAYERS
};

new g_pCvars[Cvars];

enum Forwards {
    CAN_BE_NOMINATED
};

new g_hForwards[Forwards];

new Array:g_aNomList;
new Array:g_aMapsList;
new g_hCallbackDisabled;
new g_iNomMaps[33];
new g_iLastDenominate[33];
new bool:g_bIgnoreVote = false;
new bool:g_bReturnToList[33];

new g_sPrefix[48];
new g_sCurMap[MAPNAME_LENGTH];

enum Sections {
    UNUSED_SECTION,
    MAPLIST_COMMANDS,
    NOMINATED_MAPS_COMMANDS,
    RECENT_MAPS_COMMANDS
}
enum ParserData {
    Sections:SECTION,
    MAPLIST_COMMAND_FOUND,
    NOMINATED_MAPS_COMMAND_FOUND,
    RECENT_MAPS_COMMAND_FOUND
};
new parser_info[ParserData];

public plugin_init()
{
    register_plugin(PLUGIN, VERSION + VERSION_HASH, AUTHOR);

    g_pCvars[TYPE] = register_cvar("mapm_nom_type", "0"); // 0 - standart, 1 - fixed
    g_pCvars[MAPS_IN_VOTE] = register_cvar("mapm_nom_maps_in_vote", "3");
    g_pCvars[MAPS_PER_PLAYER] = register_cvar("mapm_nom_maps_per_player", "3");
    g_pCvars[DONT_CLOSE_MENU] = register_cvar("mapm_nom_dont_close_menu", "1"); // 0 - disable, 1 - enable
    g_pCvars[DENOMINATE_TIME] = register_cvar("mapm_nom_denominate_time", "5"); // seconds
    g_pCvars[RANDOM_SORT] = register_cvar("mapm_nom_random_sort", "0"); // 0 - disable, 1 - enable
    g_pCvars[REMOVE_MAPS] = register_cvar("mapm_nom_remove_maps", "1"); // 0 - disable, 1 - enable
    g_pCvars[SHOW_LISTS] = register_cvar("mapm_nom_show_lists", "0"); // 0 - disable, 1 - enable
    g_pCvars[RETURN_TO_LIST] = register_cvar("mapm_nom_return_to_list", "1"); // 0 - disable, 1 - enable
    g_pCvars[FAST_NOMINATION] = register_cvar("mapm_nom_fast_nomination", "1"); // 0 - disable, 1 - enable
    g_pCvars[FILTER_BY_PLAYERS] = register_cvar("mapm_nom_filter_by_players", "0"); // 0 - disable, 1 - enable

    g_hForwards[CAN_BE_NOMINATED] = CreateMultiForward("mapm_can_be_nominated", ET_CONTINUE, FP_CELL, FP_STRING);

    register_clcmd("say", "clcmd_say");
    register_clcmd("say_team", "clcmd_say");

    load_settings();

    g_hCallbackDisabled = menu_makecallback("callback_disable_item");
}
load_settings()
{
    new configdir[256];
    get_localinfo("amxx_configsdir", configdir, charsmax(configdir));

    new INIParser:parser = INI_CreateParser();

    INI_SetParseEnd(parser, "ini_parse_end");
    INI_SetReaders(parser, "ini_key_value", "ini_new_section");
    new bool:result = INI_ParseFile(parser, fmt("%s/%s", configdir, SETTINGS_FILE));

    if(!result) {
        register_default_cmds();
    }
}
public ini_new_section(INIParser:handle, const section[], bool:invalid_tokens, bool:close_bracket, bool:extra_tokens, curtok, any:data)
{
    if(equal(section, "nomination_maplist_commands")) {
        parser_info[SECTION] = MAPLIST_COMMANDS;
    } else if(equal(section, "nomination_nominated_maps_commands")) {
        parser_info[SECTION] = NOMINATED_MAPS_COMMANDS;
    } else if(equal(section, "recent_maps_commands")) {
        parser_info[SECTION] = RECENT_MAPS_COMMANDS;
    } else {
        parser_info[SECTION] = UNUSED_SECTION;
    }
    return true;
}
public ini_key_value(INIParser:handle, const key[], const value[], bool:invalid_tokens, bool:equal_token, bool:quotes, curtok, any:data)
{
    switch(parser_info[SECTION]) {
        case MAPLIST_COMMANDS: {
            register_clcmd(fmt("say %s", key), "clcmd_mapslist");
            parser_info[MAPLIST_COMMAND_FOUND] = true;
        }
        case NOMINATED_MAPS_COMMANDS: {
            register_clcmd(fmt("say %s", key), "clcmd_nominated_maps");
            parser_info[NOMINATED_MAPS_COMMAND_FOUND] = true;
        }
        case RECENT_MAPS_COMMANDS: {
            register_clcmd(fmt("say %s", key), "clcmd_recent_maps");
            parser_info[RECENT_MAPS_COMMAND_FOUND] = true;
        }
    }
    return true;
}
public ini_parse_end(INIParser:handle, bool:halted, any:data)
{
    register_default_cmds();
    INI_DestroyParser(handle);
}
register_default_cmds()
{
    if(!parser_info[MAPLIST_COMMAND_FOUND]) {
        register_clcmd("say maps", "clcmd_mapslist");
        register_clcmd("say /maps", "clcmd_mapslist");
    }
    if(!parser_info[NOMINATED_MAPS_COMMAND_FOUND]) {
        register_clcmd("say nominations", "clcmd_nominated_maps");
        register_clcmd("say /nominations", "clcmd_nominated_maps");
    }
    if(!parser_info[RECENT_MAPS_COMMAND_FOUND]) {
        register_clcmd("say recentmaps", "clcmd_recent_maps");
        register_clcmd("say recent", "clcmd_recent_maps");
    }
}
public plugin_natives()
{
    get_mapname(g_sCurMap, charsmax(g_sCurMap));

    set_module_filter("module_filter_handler");
    set_native_filter("native_filter_handler");

    register_library("map_manager_nomination");
    register_native("is_nomination_ignore_vote", "native_get_ignore");
    register_native("map_nomination_set_ignore", "native_set_ignore");
}
public module_filter_handler(const library[], LibType:type)
{
    if(equal(library, "map_manager_blocklist")) {
        return PLUGIN_HANDLED;
    }
    if(equal(library, "map_manager_adv_lists")) {
        return PLUGIN_HANDLED;
    }
    return PLUGIN_CONTINUE;
}
public native_filter_handler(const native_func[], index, trap)
{
    if(equal(native_func, "mapm_get_blocked_count")) {
        return PLUGIN_HANDLED;
    }
    if(equal(native_func, "mapm_advl_get_active_lists")) {
        return PLUGIN_HANDLED;
    }
    if(equal(native_func, "mapm_advl_get_list_name")) {
        return PLUGIN_HANDLED;
    }
    if(equal(native_func, "mapm_advl_get_list_array")) {
        return PLUGIN_HANDLED;
    }
    return PLUGIN_CONTINUE;
}
public native_get_ignore(plugin, params)
{
    return g_bIgnoreVote;
}
public native_set_ignore(plugin, params)
{
    enum { arg_ignore = 1 };
    g_bIgnoreVote = bool:get_param(arg_ignore);
}
public callback_disable_item()
{
    return ITEM_DISABLED;
}
public mapm_maplist_loaded(Array:maplist, const nextmap[])
{
    g_aMapsList = maplist;

    if(!g_aNomList) {
        g_aNomList = ArrayCreate(NomStruct, 1);
    }

    if(get_num(REMOVE_MAPS)) {
        remove_maps();
    }

    mapm_get_prefix(g_sPrefix, charsmax(g_sPrefix));
}
public client_disconnected(id)
{
    if(g_iNomMaps[id]) {
        clear_nominated_maps(id);
    }
}
public clcmd_say(id)
{
    if(!is_user_connected(id)) {
        return PLUGIN_CONTINUE;
    }

    if(is_one_map_mode()) {
        return PLUGIN_CONTINUE;
    }

    new text[MAPNAME_LENGTH]; read_args(text, charsmax(text));
    remove_quotes(text); trim(text); strtolower(text);

    if(is_string_with_space(text)) {
        return PLUGIN_CONTINUE;
    }

    new map_index = mapm_get_map_index(text);

    if(map_index != INVALID_MAP_INDEX) {
        nominate_map(id, text);
        return PLUGIN_CONTINUE;
    }

    if(get_num(FAST_NOMINATION) && strlen(text) >= 3) {
        new Array:nominate_list = ArrayCreate(1, 1), array_size;

        map_index = 0;
        while( (map_index = find_similar_map(map_index, text)) != INVALID_MAP_INDEX ) {
            ArrayPushCell(nominate_list, map_index);
            array_size++;
            map_index++;
        }
        
        if(array_size == 1) {
            map_index = ArrayGetCell(nominate_list, 0);
            new map_info[MapStruct]; ArrayGetArray(g_aMapsList, map_index, map_info);
            nominate_map(id, map_info[Map]);
        } else if(array_size > 1) {
            show_nomlist(id, nominate_list, array_size);
        }
        
        ArrayDestroy(nominate_list);
    }

    return PLUGIN_CONTINUE;
}

bool:is_map_playercount_ok(map_info[MapStruct])
{
    new players_num = get_players_num();
    return (players_num >= map_info[MinPlayers] && players_num <= map_info[MaxPlayers]);
}

nominate_map(id, map[])
{
    if(is_vote_started()) {
        client_print_color(id, print_team_default, "%s^1 %L", g_sPrefix, id, "MAPM_VOTE_ALREADY_STARTED");
        return NOMINATION_FAIL;
    }

    if(is_vote_finished()) {
        client_print_color(id, print_team_default, "%s^1 %L", g_sPrefix, id, "MAPM_VOTE_ALREADY_FINISHED");
        return NOMINATION_FAIL;
    }

    if(equali(map, g_sCurMap)) {
        client_print_color(id, print_team_default, "%s^1 %L", g_sPrefix, id, "MAPM_NOM_NOT_AVAILABLE_MAP");
        return NOMINATION_FAIL;
    }

    if(mapm_get_blocked_count(map)) {
        client_print_color(id, print_team_default, "%s^1 %L", g_sPrefix, id, "MAPM_NOM_NOT_AVAILABLE_MAP");
        return NOMINATION_FAIL;
    }

    if(get_num(FILTER_BY_PLAYERS) || map_scheduler_cleanup_window_active()) {
        new map_index = mapm_get_map_index(map);
        if(map_index != INVALID_MAP_INDEX) {
            new map_info[MapStruct], players_num;
            ArrayGetArray(g_aMapsList, map_index, map_info);
            players_num = get_players_num();
            if(players_num < map_info[MinPlayers] || players_num > map_info[MaxPlayers]) {
                client_print_color(id, print_team_default, "%s^1 %L", g_sPrefix, id, "MAPM_NOM_ONLINE_MINMAX", map, map_info[MinPlayers], map_info[MaxPlayers], players_num);
                return NOMINATION_FAIL;
            }
        }
    }

    new nom_info[NomStruct], name[32];
    get_user_name(id, name, charsmax(name));
    
    new nom_index = map_nominated(map);
    if(nom_index != INVALID_MAP_INDEX) {
        ArrayGetArray(g_aNomList, nom_index, nom_info);
        if(id != nom_info[NomPlayer]) {
            client_print_color(id, print_team_default, "%s^1 %L", g_sPrefix, id, "MAPM_NOM_ALREADY_NOM");
            return NOMINATION_FAIL;
        }

        new systime = get_systime();
        if(g_iLastDenominate[id] + get_num(DENOMINATE_TIME) > systime) {
            client_print_color(id, print_team_default, "%s^1 %L", g_sPrefix, id, "MAPM_NOM_SPAM");
            return NOMINATION_FAIL;
        }

        g_iLastDenominate[id] = systime;
        g_iNomMaps[id]--;
        ArrayDeleteItem(g_aNomList, nom_index);
        
        client_print_color(0, id, "%s^3 %L", g_sPrefix, LANG_PLAYER, "MAPM_NOM_REMOVE_NOM", name, map);
        return NOMINATION_REMOVED;
    }

    if(get_num(TYPE) == TYPE_FIXED && ArraySize(g_aNomList) >= get_num(MAPS_IN_VOTE)) {
        client_print_color(id, print_team_default, "%s^1 %L", g_sPrefix, id, "MAPM_NOM_CANT_NOM2");
        return NOMINATION_FAIL;
    }

    if(g_iNomMaps[id] >= get_num(MAPS_PER_PLAYER)) {
        client_print_color(id, print_team_default, "%s^1 %L", g_sPrefix, id, "MAPM_NOM_CANT_NOM");
        return NOMINATION_FAIL;
    }

    new ret;
    ExecuteForward(g_hForwards[CAN_BE_NOMINATED], ret, id, map);

    if(ret == NOMINATION_BLOCKED) {
        return NOMINATION_FAIL;
    }
    
    copy(nom_info[NomMap], charsmax(nom_info[NomMap]), map);
    nom_info[NomPlayer] = id;
    ArrayPushArray(g_aNomList, nom_info);
    
    g_iNomMaps[id]++;
    
    client_print_color(0, id, "%s^3 %L", g_sPrefix, LANG_PLAYER, "MAPM_NOM_MAP", name, map);
    
    return NOMINATION_SUCCESS;
}
show_nomlist(id, Array: array, size)
{
    if(!is_user_connected(id)) {
        return;
    }

    new text[64]; formatex(text, charsmax(text), "%L", LANG_PLAYER, "MAPM_MENU_FAST_NOM");
    new menu = menu_create(text, "nomlist_handler");
    new map_info[MapStruct], item_name[MAPNAME_LENGTH + 16], map_index, nom_index, block_count;
    
    for(new i; i < size; i++) {
        map_index = ArrayGetCell(array, i);
        ArrayGetArray(g_aMapsList, map_index, map_info);

        if(equali(map_info[Map], g_sCurMap)) {
            continue;
        }

        if(get_num(FILTER_BY_PLAYERS) && !is_map_playercount_ok(map_info)) {
            continue;
        }

        nom_index = map_nominated(map_info[Map]);
        block_count = mapm_get_blocked_count(map_info[Map]);

        if(block_count) {
            formatex(item_name, charsmax(item_name), "%s[\r%d\d]", map_info[Map], block_count);
            menu_additem(menu, item_name, .callback = g_hCallbackDisabled);
        } else if(nom_index != INVALID_MAP_INDEX) {
            new nom_info[NomStruct]; ArrayGetArray(g_aNomList, nom_index, nom_info);
            if(id == nom_info[NomPlayer]) {
                formatex(item_name, charsmax(item_name), "%s[\y*\w]", map_info[Map]);
                menu_additem(menu, item_name);
            } else {
                formatex(item_name, charsmax(item_name), "%s[\y*\d]", map_info[Map]);
                menu_additem(menu, item_name, .callback = g_hCallbackDisabled);
            }
        } else {
            menu_additem(menu, map_info[Map]);
        }
    }

    formatex(text, charsmax(text), "%L", id, "MAPM_MENU_BACK");
    menu_setprop(menu, MPROP_BACKNAME, text);
    formatex(text, charsmax(text), "%L", id, "MAPM_MENU_NEXT");
    menu_setprop(menu, MPROP_NEXTNAME, text);
    formatex(text, charsmax(text), "%L", id, "MAPM_MENU_EXIT");
    menu_setprop(menu, MPROP_EXITNAME, text);
    
    menu_display(id, menu);
}
public nomlist_handler(id, menu, item)
{
    if(!is_user_connected(id)) {
        menu_destroy(menu);
        return PLUGIN_HANDLED;
    }

    if(item == MENU_EXIT) {
        menu_destroy(menu);
        return PLUGIN_HANDLED;
    }
    
    new item_info[8], item_name[MAPNAME_LENGTH + 16], access, callback;
    menu_item_getinfo(menu, item, access, item_info, charsmax(item_info), item_name, charsmax(item_name), callback);

    trim_bracket(item_name);
    new nominated = nominate_map(id, item_name);
    
    if(nominated == NOMINATION_REMOVED) {
        menu_destroy(menu);
    } else if(get_num(DONT_CLOSE_MENU)) {
        if(nominated == NOMINATION_SUCCESS) {
            format(item_name, charsmax(item_name), "%s[\y*\w]", item_name);
            menu_item_setname(menu, item, item_name);
        }
        menu_display(id, menu);
    } else {
        menu_destroy(menu);
    }
    
    return PLUGIN_HANDLED;
}
public clcmd_mapslist(id)
{
    if(is_one_map_mode()) {
        return PLUGIN_HANDLED;
    }
    if(!is_user_connected(id)) {
        return PLUGIN_HANDLED;
    }
    if(!g_aMapsList) {
        return PLUGIN_HANDLED;
    }

    if(get_num(SHOW_LISTS) && mapm_advl_get_active_lists() > 1) {
        g_bReturnToList[id] = false;
        show_lists_menu(id);
    } else {
        show_nomination_menu(id, g_aMapsList);
    }

    return PLUGIN_CONTINUE;
}
public clcmd_recent_maps(id)
{
    if(!g_aMapsList) {
        return PLUGIN_HANDLED;
    }
    new szBuffer[192];
    new size = ArraySize(g_aMapsList);
    new map_info[MapStruct];
    new iPos, lines;
    new bool:has_maps = false;

    if(size > 0) {
        new imaps = min(get_cvar_num("mapm_blocklist_ban_last_maps"), 20) + 1;
        new Array:mapstrings = ArrayCreate(MAPNAME_LENGTH, imaps);

        for(new i; i < imaps; i++) {
            ArrayPushString(mapstrings, "");
        }
        for(new i; i < size; i++) {
            ArrayGetArray(g_aMapsList, i, map_info);
            new block_count = mapm_get_blocked_count(map_info[Map]);
            if(block_count > 0 && block_count < imaps) {
                ArraySetString(mapstrings, block_count, map_info[Map]);
            }
        }

        new bool:skipfirst = true;
        for(new i = imaps - 1; i >= 0; i--) {
            new szMap[MAPNAME_LENGTH];
            ArrayGetString(mapstrings, i, szMap, charsmax(szMap));
            if(strlen(szMap) > 0) {
                has_maps = true;
                if(!skipfirst) {
                    if(iPos + strlen(szMap) + 2 > 160) {
                        if(lines == 0) {
                            client_print_color(0, id, "%s^1 %L", g_sPrefix, LANG_PLAYER, "MAPM_NOM_RECENT_MAPS", szBuffer);
                        } else {
                            client_print_color(0, id, "%s^1 %s", g_sPrefix, szBuffer);
                        }
                        iPos = 0;
                        szBuffer[0] = 0;
                        lines++;
                    }
                    iPos += formatex(szBuffer[iPos], charsmax(szBuffer) - iPos, ", %s", szMap);
                } else {
                    iPos = formatex(szBuffer, charsmax(szBuffer), "%s", szMap);
                }
                skipfirst = false;
            }
        }

        if(iPos > 0) {
            if(lines == 0) {
                client_print_color(0, id, "%s^1 %L", g_sPrefix, LANG_PLAYER, "MAPM_NOM_RECENT_MAPS", szBuffer);
            } else {
                client_print_color(0, id, "%s^1 %s", g_sPrefix, szBuffer);
            }
        }

        ArrayDestroy(mapstrings);
    }

    if(!has_maps) {
        client_print_color(0, id, "%s^1 %L", g_sPrefix, LANG_PLAYER, "MAPM_NOM_NORECENT_MAPS");
    }

    return PLUGIN_HANDLED;
}
show_lists_menu(id)
{
    if(!is_user_connected(id)) {
        return;
    }

    new text[64];
    // TODO: add ML
    new menu = menu_create("Maps lists:", "lists_handler");

    new list[32], size = mapm_advl_get_active_lists();
    for(new i; i < size; i++) {
        mapm_advl_get_list_name(i, list, charsmax(list));
        menu_additem(menu, list);
    }

    formatex(text, charsmax(text), "%L", id, "MAPM_MENU_BACK");
    menu_setprop(menu, MPROP_BACKNAME, text);
    formatex(text, charsmax(text), "%L", id, "MAPM_MENU_NEXT");
    menu_setprop(menu, MPROP_NEXTNAME, text);
    formatex(text, charsmax(text), "%L", id, "MAPM_MENU_EXIT");
    menu_setprop(menu, MPROP_EXITNAME, text);
    
    menu_display(id, menu);
}
public lists_handler(id, menu, item)
{
    if(item == MENU_EXIT) {
        menu_destroy(menu);
        return PLUGIN_HANDLED;
    }

    menu_destroy(menu);

    if(!is_user_connected(id)) {
        return PLUGIN_HANDLED;
    }

    if(item >= mapm_advl_get_active_lists()) {
        clcmd_mapslist(id);
        return PLUGIN_HANDLED;
    }
    
    new list_name[32];
    mapm_advl_get_list_name(item, list_name, charsmax(list_name));
    new Array:maplist = mapm_advl_get_list_array(item);

    g_bReturnToList[id] = true;

    show_nomination_menu(id, maplist, list_name);

    return PLUGIN_HANDLED;
}
show_nomination_menu(id, Array:maplist, custom_title[] = "")
{
    if(!is_user_connected(id)) {
        return;
    }

    new text[64];
    if(!custom_title[0]) {
        formatex(text, charsmax(text), "%L", LANG_PLAYER, "MAPM_MENU_MAP_LIST");
    } else {
        formatex(text, charsmax(text), "%s", custom_title);
    }
    new menu = menu_create(text, "mapslist_handler");
    
    new map_info[MapStruct], item_name[MAPNAME_LENGTH + 16], block_count, size = ArraySize(maplist);
    new random_sort = get_num(RANDOM_SORT), Array:array = ArrayCreate(1, 1);

    if(random_sort) {
        for(new j; j < size; j++) {
            ArrayPushCell(array, j);
        }
        for(new j = size - 1; j > 0; j--) {
            new k = random_num(0, j);
            new temp = ArrayGetCell(array, j);
            ArraySetCell(array, j, ArrayGetCell(array, k));
            ArraySetCell(array, k, temp);
        }
    }

    for(new i = 0, index, nom_index; i < size; i++) {
        if(random_sort) {
            index = ArrayGetCell(array, i);
        } else {
            index = i;
        }

        ArrayGetArray(maplist, index, map_info);

        if(equali(map_info[Map], g_sCurMap)) {
            continue;
        }

        if(get_num(FILTER_BY_PLAYERS) && !is_map_playercount_ok(map_info)) {
            continue;
        }

        nom_index = map_nominated(map_info[Map]);
        block_count = mapm_get_blocked_count(map_info[Map]);
        
        if(block_count) {
            formatex(item_name, charsmax(item_name), "%s[\r%d\d]", map_info[Map], block_count);
            menu_additem(menu, item_name, .callback = g_hCallbackDisabled);
        } else if(nom_index != INVALID_MAP_INDEX) {
            new nom_info[NomStruct]; ArrayGetArray(g_aNomList, nom_index, nom_info);
            if(id == nom_info[NomPlayer]) {
                formatex(item_name, charsmax(item_name), "%s[\y*\w]", map_info[Map]);
                menu_additem(menu, item_name);
            } else {
                formatex(item_name, charsmax(item_name), "%s[\y*\d]", map_info[Map]);
                menu_additem(menu, item_name, .callback = g_hCallbackDisabled);
            }
        } else {
            menu_additem(menu, map_info[Map]);
        }
    }

    ArrayDestroy(array);

    formatex(text, charsmax(text), "%L", id, "MAPM_MENU_BACK");
    menu_setprop(menu, MPROP_BACKNAME, text);
    formatex(text, charsmax(text), "%L", id, "MAPM_MENU_NEXT");
    menu_setprop(menu, MPROP_NEXTNAME, text);
    formatex(text, charsmax(text), "%L", id, "MAPM_MENU_EXIT");
    menu_setprop(menu, MPROP_EXITNAME, text);
    
    menu_display(id, menu);
}
public mapslist_handler(id, menu, item)
{
    if(!is_user_connected(id)) {
        menu_destroy(menu);
        return PLUGIN_HANDLED;
    }

    if(item == MENU_EXIT) {
        menu_destroy(menu);
        
        if(g_bReturnToList[id] && get_num(RETURN_TO_LIST)) {
            g_bReturnToList[id] = false;
            show_lists_menu(id);
        }

        return PLUGIN_HANDLED;
    }
    
    new item_info[8], item_name[MAPNAME_LENGTH + 16], access, callback;
    menu_item_getinfo(menu, item, access, item_info, charsmax(item_info), item_name, charsmax(item_name), callback);
    
    trim_bracket(item_name);
    new nominated = nominate_map(id, item_name);
    
    if(nominated == NOMINATION_REMOVED) {
        menu_destroy(menu);
    } else if(g_iNomMaps[id] < get_num(MAPS_PER_PLAYER) || get_num(DONT_CLOSE_MENU)) {
        if(nominated == NOMINATION_SUCCESS) {
            format(item_name, charsmax(item_name), "%s[\y*\w]", item_name);
            menu_item_setname(menu, item, item_name);
        }
        menu_display(id, menu, item / 7);
    } else {
        menu_destroy(menu);
    }
    
    return PLUGIN_HANDLED;
}

public clcmd_nominated_maps(id)
{
    if(!g_aNomList) {
        return PLUGIN_HANDLED;
    }
    new size = ArraySize(g_aNomList);

    if(!size) {
        client_print_color(id, print_team_default, "%s ^1%L", g_sPrefix, id, "MAPM_NOM_NOMINATED_NOTHING");
        return PLUGIN_HANDLED;
    }

    client_print_color(id, print_team_default, "%s ^1%L", g_sPrefix, id, "MAPM_NOM_NOMINATED_LIST");

    new nom_info[NomStruct];
    new nominated_list[240], len, map_len;

    for(new i; i < size; i++) {
        ArrayGetArray(g_aNomList, i, nom_info);
        map_len = strlen(nom_info[NomMap]);

        if(len + map_len > 160) {
            nominated_list[len - 2] = 0;
            client_print_color(id, print_team_default, "%s ^1%s", g_sPrefix, nominated_list);
            nominated_list[0] = 0;
            len = 0;
        }

        len = formatex(nominated_list, charsmax(nominated_list), "%s%s, ", nominated_list, nom_info[NomMap]);
    }

    nominated_list[len - 2] = 0;
    client_print_color(id, print_team_default, "%s ^1%s.", g_sPrefix, nominated_list);

    return PLUGIN_HANDLED;
}

public mapm_prepare_votelist(type)
{
    if(g_bIgnoreVote) {
        return;
    }
    new nom_info[NomStruct];
    new max_items = min(mapm_get_votelist_size(), get_num(MAPS_IN_VOTE));
    new Array:a = ArrayCreate(MAPNAME_LENGTH, 0);
    for(new i = mapm_get_count_maps_in_vote(), result, index; i < max_items && ArraySize(g_aNomList); i++) {
        index = random_num(0, ArraySize(g_aNomList) - 1);
        ArrayGetArray(g_aNomList, index, nom_info);
        ArrayDeleteItem(g_aNomList, index);
        g_iNomMaps[nom_info[NomPlayer]]--;

        result = mapm_push_map_to_votelist(nom_info[NomMap], PUSH_BY_NOMINATION);
        if(result != PUSH_SUCCESS) {
            i--;
            if(result == PUSH_BLOCKED) {
                ArrayPushString(a, nom_info[NomMap]);
            }
        }
    }

    new size = ArraySize(a);
    if(size) {
        new removed_maps[192], map[MAPNAME_LENGTH], len;
        for(new i; i < size; i++) {
            ArrayGetString(a, i, map, charsmax(map));
            len += formatex(removed_maps[len], charsmax(removed_maps) - len, "%s, ", map);
        }
        removed_maps[len - 2] = 0;
        client_print_color(0, print_team_default, "%s ^1%L.", g_sPrefix, LANG_PLAYER, "MAPM_NOM_REMOVED_MAPS", removed_maps);
    }
    ArrayDestroy(a);
}

public mapm_scheduler_vote_soon()
{
    if(g_bIgnoreVote || is_vote_started() || is_vote_finished() || !g_aNomList || !g_aMapsList) {
        return;
    }

    cleanup_nominations();
}

cleanup_nominations()
{
    new size = ArraySize(g_aNomList);
    if(!size) {
        return;
    }

    new players_num = get_players_num();
    if(!players_num) {
        return;
    }

    new Array:removed = ArrayCreate(MAPNAME_LENGTH, 1);
    new nom_info[NomStruct], map_info[MapStruct], map_index;

    for(new i = size - 1; i >= 0; i--) {
        ArrayGetArray(g_aNomList, i, nom_info);
        map_index = mapm_get_map_index(nom_info[NomMap]);
        if(map_index == INVALID_MAP_INDEX) {
            continue;
        }

        ArrayGetArray(g_aMapsList, map_index, map_info);
        if(players_num >= map_info[MinPlayers] && players_num <= map_info[MaxPlayers]) {
            continue;
        }

        if(nom_info[NomPlayer] > 0 && nom_info[NomPlayer] < sizeof(g_iNomMaps)) {
            g_iNomMaps[nom_info[NomPlayer]] = max(g_iNomMaps[nom_info[NomPlayer]] - 1, 0);
        }

        ArrayDeleteItem(g_aNomList, i);
        ArrayPushString(removed, nom_info[NomMap]);
    }

    if(ArraySize(removed)) {
        print_removed_nominations(removed);
    }

    ArrayDestroy(removed);
}
print_removed_nominations(Array:removed)
{
    new szBuffer[192], szMap[MAPNAME_LENGTH], iPos, lines, needed;
    for(new i, size = ArraySize(removed); i < size; i++) {
        ArrayGetString(removed, i, szMap, charsmax(szMap));
        needed = strlen(szMap) + (iPos ? 2 : 0);

        if(iPos + needed > 160 && iPos > 0) {
            if(lines == 0) {
                client_print_color(0, print_team_default, "%s^1 %L", g_sPrefix, LANG_PLAYER, "MAPM_NOM_CLEANUP_REMOVED", szBuffer);
            } else {
                client_print_color(0, print_team_default, "%s^1 %s", g_sPrefix, szBuffer);
            }
            iPos = 0;
            szBuffer[0] = 0;
            lines++;
        }

        iPos += formatex(szBuffer[iPos], charsmax(szBuffer) - iPos, "%s%s", iPos ? ", " : "", szMap);
    }

    if(iPos > 0) {
        if(lines == 0) {
            client_print_color(0, print_team_default, "%s^1 %L", g_sPrefix, LANG_PLAYER, "MAPM_NOM_CLEANUP_REMOVED", szBuffer);
        } else {
            client_print_color(0, print_team_default, "%s^1 %s", g_sPrefix, szBuffer);
        }
    }
}

map_nominated(map[])
{
    new nom_info[NomStruct], size = ArraySize(g_aNomList);
    for(new i; i < size; i++) {
        ArrayGetArray(g_aNomList, i, nom_info);
        if(equali(map, nom_info[NomMap])) {
            return i;
        }
    }
    return INVALID_MAP_INDEX;
}
clear_nominated_maps(id)
{
    new nom_info[NomStruct];
    for(new i = ArraySize(g_aNomList) - 1; i >= 0 ; i--) {
        ArrayGetArray(g_aNomList, i, nom_info);
        if(id == nom_info[NomPlayer]) {
            ArrayDeleteItem(g_aNomList, i);
            if(!--g_iNomMaps[id]) {
                break;
            }
        }
    }
}
find_similar_map(map_index, string[MAPNAME_LENGTH])
{
    new map_info[MapStruct], end = ArraySize(g_aMapsList);
    for(new i = map_index; i < end; i++) {
        ArrayGetArray(g_aMapsList, i, map_info);
        if(equali(map_info[Map], g_sCurMap)) {
            continue;
        }
        if(containi(map_info[Map], string) != -1) {
            return i;
        }
    }
    return INVALID_MAP_INDEX;
}
remove_maps()
{
    new nom_info[NomStruct];
    for(new i; i < ArraySize(g_aNomList); i++) {
        ArrayGetArray(g_aNomList, i, nom_info);
        if(mapm_get_map_index(nom_info[NomMap]) == INVALID_MAP_INDEX) {
            g_iNomMaps[nom_info[NomPlayer]]--;
            ArrayDeleteItem(g_aNomList, i--);
        }
    }
}
public plugin_end()
{
    if(g_aNomList != Invalid_Array) {
        ArrayDestroy(g_aNomList);
    }
    if(g_hForwards[CAN_BE_NOMINATED] != -1) {
        DestroyForward(g_hForwards[CAN_BE_NOMINATED]);
    }
}
