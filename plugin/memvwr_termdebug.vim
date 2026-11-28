" Plugin:      Memvwr - termdebug integration
" Author:      J. Paulo Seibt <jpseibt@gmail.com>
" Created:     2026 Oct 20
" License:     MIT (https://opensource.org/license/mit/)
" Last Change: 2026 Oct 20

if exists('g:loaded_memvwr_termdebug') | finish | endif
let g:loaded_memvwr_termdebug = 1

"============================================================
" Memvwr integration with termdebug
"============================================================
"TODO notes:
" [x] add cursor area evaluation.
" [ ] add hotkeys with `setup/teardown` approach.
"  ^- NOTE: maybe it could be an option like `g:termdebug_config['map_K']`.
" [_] memvwr update solution, aware of current address space. Currently, there is a refresh command that
"  ^  should work even in different stack frames, as the start and stop addressess are normalized.
" NOTE: maybe an option to re-TdbgSetMemvwr() on each breakpoint.
" [o] look into GDB/MI interface (https://sourceware.org/gdb/current/onlinedocs/gdb.html/GDB_002fMI.html).
" [o] poke memory of debuggee (termdebug).
" [ ] improve MI msg parsing and command args.
" [ ] validate and improve runtime `termdebug.vim` patches.

let s:gdb_dump_is_little_endian = 1

" -2 will trigger a call to MemvwrRestoreLastValidCursor(win_getid()) after seting a new Memvwr
let s:set_cursor_to_blob_idx = -1
let s:last_byte_count = 0
let s:last_start_addr_hex_str = ''
let s:last_stop_addr_hex_str  = ''

" Uses GDB's `dump binary ...` and read it from disk
function! s:MemvwrTdbgSetView(start_addr, byte_count)
  let s:poke_entries = {}

  "------------------------------
  " Normalize START and STOP address
  "
  let l:start_addr_value = -1

  " Check if START is already a hex literal string
  if type(a:start_addr) == v:t_string && a:start_addr =~? '^0x[0-9a-f]\+$'
    let l:start_addr_value = str2nr(a:start_addr, 16)
  endif

  " If START is an expression, evaluate start address from GDB value dump
  if l:start_addr_value == -1
    let l:temp_file_start_addr_dump = tempname()
    let l:gdb_cmd = printf("dump binary value %s (unsigned long long)%s", l:temp_file_start_addr_dump, a:start_addr)
    call TermDebugSendCommand(l:gdb_cmd)

    " Try to read binary dump file written by GDB
    let l:counter     = 0
    let l:counter_max = 10
    while getfsize(l:temp_file_start_addr_dump) <= 0 && l:counter < l:counter_max
      let l:counter += 1
      sleep 10m
    endwhile

    sleep 10m
    let l:start_addr_blob = readblob(l:temp_file_start_addr_dump)
    if empty(l:start_addr_blob)
      echomsg '[s:MemvwrTdbgSetView] Empty blob from readblob("' . l:temp_file_start_addr_dump . '"). Aborting...'
      echomsg "\t GDB Command: " . l:gdb_cmd
      call delete(l:temp_file_start_addr_dump)
      return
    endif

    let l:start_addr_value = MemvwrParseUint64(l:start_addr_blob, s:gdb_dump_is_little_endian)
    call delete(l:temp_file_start_addr_dump)
  endif

  let l:start_addr_hex_str = printf("0x%x", l:start_addr_value)
  let l:stop_addr_hex_str  = printf("0x%x", l:start_addr_value + a:byte_count)

  "------------------------------
  " Setup Memvwr from GDB memory dump
  "
  let l:temp_file_mem_dump = tempname()
  let l:gdb_cmd = printf("dump binary memory %s (char*)%s (char*)%s", l:temp_file_mem_dump, l:start_addr_hex_str, l:stop_addr_hex_str)
  call TermDebugSendCommand(l:gdb_cmd)

   " Try to read binary dump file written by GDB
  let l:counter     = 0
  let l:counter_max = 10
  while getfsize(l:temp_file_mem_dump) <= 0 && l:counter < l:counter_max
    let l:counter += 1
    sleep 10m
  endwhile

  sleep 10m
  let l:mem_blob = readblob(l:temp_file_mem_dump)
  if empty(l:mem_blob)
    echomsg '[s:MemvwrTdbgSetView] Empty blob from readblob("' . l:temp_file_mem_dump . '"). Aborting...'
    echomsg "\t GDB Command: " . l:gdb_cmd
    call delete(l:temp_file_mem_dump)
    return
  endif
  call delete(l:temp_file_mem_dump)

  call MemvwrFromBlob(l:mem_blob, l:start_addr_value)

  " Save it for refresh
  let s:last_byte_count         = a:byte_count
  let s:last_start_addr_hex_str = l:start_addr_hex_str
  let s:last_stop_addr_hex_str  = l:stop_addr_hex_str

  if s:set_cursor_to_blob_idx >= 0
    call MemvwrSetCursorToByte(s:set_cursor_to_blob_idx)
    let s:set_cursor_to_blob_idx = -1
  elseif s:set_cursor_to_blob_idx == -2
    call MemvwrRestoreLastValidCursor(win_getid())
    let s:set_cursor_to_blob_idx = -1
  endif
endfunction


"==================================================
" Termdebug's GDB/MI Hook
"==================================================
" -> PATCHING Neovim's $VIMRUNTIME/pack/dist/opt/termdebug/plugin/termdebug.vim:
" NOTE: Add declaration and initialization of mi_token and mi_callbacks:
" ` ...
" let s:parsing_disasm_msg = 0
" let s:asm_lines = []
" let s:asm_addr = ''
"
" #ADD
" let s:mi_token = 0
" let s:mi_callbacks = {}
" #END
" ...
"
" func s:StartDebug_internal(dict)
"   ...
"   let s:asmbufnr = 0
"   let s:varwin = 0
"   let s:varbufnr = 0
"
" #ADD
"   let s:mi_token = 0
"   let s:mi_callbacks = {}
" #END
"   if exists('#User#TermdebugStartPre')
"   ... `
"
" NOTE: Add new global TermDebugSendMICommand() function:
" ` ...
" " Send a command to gdb.  "cmd" is the string without line terminator.
" func s:SendCommand(cmd)
"   ...
" endfunc
"
" #ADD
" " Send GDB/MI command and add option to setup a callback function
" " with the MI result record.
" " Returns the command token number used.
" func TermDebugSendMICommand(cmd, callback=v:null)
"   let s:mi_token += 1
"   let token = string(s:mi_token)
"   if type(a:callback) == v:t_func
"     let s:mi_callbacks[token] = a:callback
"   endif
"   call s:SendCommand($'{token}{trim(a:cmd)}')
"   return s:mi_token
" endfunc
" #END
"
" " This is global so that a user can create their mappings with this.
" func TermDebugSendCommand(cmd)
"   ... `

" NOTE: Edit s:CommOutput() to check for tokenized MI messages
"       that have a callback value pair:
" ` ...
" func s:CommOutput(job_id, msgs, event)
"   ...
" #CHANGE
"       if msg =~ '^\(\*stopped\|\*running\|=thread-selected\)'
"         call s:HandleCursor(msg)
" #TO
"       let caret_idx = stridx(msg, '^')
"       let token = caret_idx > 0 ? msg[: caret_idx-1] : ''
"       if !empty(token) && has_key(s:mi_callbacks, token)
"         let Cb = remove(s:mi_callbacks, token)
"         call Cb(msg)
"       elseif msg =~ '^\(\*stopped\|\*running\|=thread-selected\)'
"         call s:HandleCursor(msg)
" #END
"   ... `

" -> PATCHING Vim's (Vim9) $VIMRUNTIME/pack/dist/opt/termdebug/plugin/termdebug.vim:
" NOTE: Add declaration and initialization of mi_token and mi_callbacks:
" ` ...
" var saved_minus_map: dict<any>
"
" @ADD
" var mi_token: number
" var mi_callbacks: dict<func>
" @END
"
" def InitScriptVariables()
"   ...
"
"   saved_K_map = maparg('K', 'n', false, true)
"   saved_plus_map = maparg('+', 'n', false, true)
"   saved_minus_map = maparg('-', 'n', false, true)
"   saved_visual_K_map = maparg('K', 'x', false, true)
"
" @ADD
"   mi_token = 0
"   mi_callbacks = {}
" @END
"
"   if has('menu')
"     saved_mousemodel = &mousemodel
"   endif
" enddef
"
" def SanityCheck(): bool
"   ... `

" NOTE: Add new global TermDebugSendMICommand() function:
" ` ...
" # Send a command to gdb.  "cmd" is the string without line terminator.
" def SendCommand(cmd: string)
"   ...
" enddef
"
" # Interrupt or stop the program
" def StopCommand()
"   ...
" enddef
"
" # Continue the program
" def ContinueCommand()
"   ...
" enddef
"
" @ADD
" # Send GDB/MI command and add option to setup a callback function
" # with the MI result record.
" # Returns the command token number used.
" def g:TermDebugSendMICommand(cmd: string, callback: func = null_function): number
"   mi_token += 1
"   var token = string(mi_token)
"   if callback != null_function
"     mi_callbacks[token] = callback
"   endif
"   SendCommand($'{mi_token}{trim(cmd)}')
"   return mi_token
" enddef
" @END
"
" # This is global so that a user can create their mappings with this.
" def g:TermDebugSendCommand(cmd: string)
"   if way is Way.Prompt
"   ... `

" NOTE: Edit CommOutput() to check for tokenized MI messages
"       that have a callback value pair:
" ` ...
" # Handle a message received from gdb on the GDB/MI interface.
" def CommOutput(chan: channel, message: string)
"   ...
" @CHANGE
"     elseif msg != ''
"       if msg =~ '^\(\*stopped\|\*running\|=thread-selected\)'
"         HandleCursor(msg)
" @TO
"     elseif msg != ''
"       var caret_idx = stridx(msg, '^')
"       var token = caret_idx > 0 ? msg[: caret_idx - 1] : ''
"       if !empty(token) && has_key(mi_callbacks, token)
"         var Cb = remove(mi_callbacks, token)
"         call Cb(msg)
"       elseif msg =~ '^\(\*stopped\|\*running\|=thread-selected\)'
"         HandleCursor(msg)
" @END
"   ... `


" Example msg_str from GDB/MI:
"   {token}^done,memory=[{begin="0xbffff154",offset="0x00000000",end="0xbffff15e",contents="01000000020000000300"}]

" NOTE: this function is only called from `termdebug.vim -> CommOutput()`
function! s:MemvwrTdbgGDBCommOutput(msg_str)
  "echomsg '~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~'
  "echomsg '[s:MemvwrTdbgGDBCommOutput] a:msg_str: ' . a:msg_str
  "echomsg '~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~'

  if a:msg_str[stridx(a:msg_str, '^') :] =~ '^\^error'
    echomsg '[s:MemvwrTdbgGDBCommOutput] error message received from GDB: ' . a:msg_str
    return
  endif

  " Parse the MI output into a dict
  " TODO: need to be more careful when filling the dict
  let l:dict = {}

  let l:begin_idx_start = matchend(a:msg_str, 'begin="')
  let l:begin_idx_end   = matchend(a:msg_str, '"', l:begin_idx_start) - 2
  let l:dict['begin']   = a:msg_str[l:begin_idx_start : l:begin_idx_end]

  let l:offset_idx_start = matchend(a:msg_str, 'offset="', l:begin_idx_end)
  let l:offset_idx_end   = matchend(a:msg_str, '"', l:offset_idx_start) - 2
  let l:dict['offset']   = a:msg_str[l:offset_idx_start : l:offset_idx_end]

  let l:end_idx_start = matchend(a:msg_str, 'end="', l:offset_idx_end)
  let l:end_idx_end   = matchend(a:msg_str, '"', l:end_idx_start) - 2
  let l:dict['end']   = a:msg_str[l:end_idx_start : l:end_idx_end]

  let l:contents_idx_start = matchend(a:msg_str, 'contents="', l:end_idx_end)
  let l:contents_idx_end   = matchend(a:msg_str, '"', l:contents_idx_start) - 2
  let l:dict['contents']   = a:msg_str[l:contents_idx_start : l:contents_idx_end]

  let l:blob = eval('0z' . l:dict['contents'])
  "echomsg string(l:dict)

  let l:start_addr_value = str2nr(l:dict['begin'], 16)
  let l:stop_addr_value  = str2nr(l:dict['end'], 16)

  call MemvwrFromBlob(l:blob, l:start_addr_value)

  " Save it for refresh
  let s:last_byte_count         = l:stop_addr_value - l:start_addr_value
  let s:last_start_addr_hex_str = l:dict['begin']
  let s:last_stop_addr_hex_str  = l:dict['end']

  if s:set_cursor_to_blob_idx >= 0
    call MemvwrSetCursorToByte(s:set_cursor_to_blob_idx)
    let s:set_cursor_to_blob_idx = -1
  elseif s:set_cursor_to_blob_idx == -2
    call MemvwrRestoreLastValidCursor(win_getid())
    let s:set_cursor_to_blob_idx = -1
  endif
endfunction

function! s:MemvwrTdbgSetViewComm(start_addr, bytes)
  let s:poke_entries = {}

  let l:gdb_cmd = printf('-data-read-memory-bytes "%s" %d', a:start_addr, a:bytes)
  call TermDebugSendMICommand(l:gdb_cmd, function('<SID>MemvwrTdbgGDBCommOutput'))
  " if the command succeeds, termdebug should forward the GDB/MI result record using MemvwrTdbgGDBCommOutput(msg)
endfunction

"------------------------------
" Poking debuggee memory
"
let s:poke_entries = {} " Stored context for validation and rollback (if needed)

" Used as the function callback in g:Memvwr_edit_byte_cb.
" Setup byte poke entry and GDB command for it. Validated in s:MemvwrTdbgCheckPoke().
" NOTE: no argument checking here, as the callback is called only after after
"       memvwr.vim > s:MemvwrCheckEditedByte().
" NOTE: Context dict keys-values: { idx, abs_addr, prev_val, new_val },
"       see memvwr.vim > s:MemvwrWriteEditedByte().
function! s:MemvwrTdbgPokeByte(ctx)
  if exists(':MemvwrTdbgComm')
    let l:gdb_cmd = printf("-data-evaluate-expression \"*(unsigned char*)0x%x = 0x%02x\"", a:ctx['abs_addr'], a:ctx['new_val'])
    let l:token = TermDebugSendMICommand(l:gdb_cmd, function('<SID>MemvwrTdbgCheckPoke'))
    let s:poke_entries[string(l:token)] = a:ctx
  else
    let l:gdb_cmd = printf("set *(unsigned char*)0x%x = 0x%02x", a:ctx['abs_addr'], a:ctx['new_val'])
    call TermDebugSendCommand(l:gdb_cmd)
    " can only hope it works
    echomsg '[s:MemvwrTdbgPokeByte] Unable to check if the memory poke succeeded.'
    echohl WarningMsg | echo 'UNABLE TO CHECK POKE! If an error message appear, revert the Memvwr last edited byte with [u] or run :MemvwrTdbgRefresh' | echohl None
  endif
endfunction

function! s:MemvwrTdbgCheckPoke(msg_str)
  "echomsg '~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~'
  "echomsg '[s:MemvwrTdbgCheckPoke] msg_str: ' . a:msg_str
  "echomsg '~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~'

  let l:caret_idx = stridx(a:msg_str, '^')
  let l:token = l:caret_idx > 0 ? a:msg_str[: l:caret_idx-1] : ''

  if !empty(l:token) && has_key(s:poke_entries, l:token)
    let l:poke_ctx = remove(s:poke_entries, l:token)

    if a:msg_str[l:caret_idx :] =~ '^\^error'
      " Rollback byte edit and set a:notify=0
      call MemvwrEditByte(l:poke_ctx['idx'], l:poke_ctx['prev_val'], 0)
      echomsg '[s:MemvwrTdbgCheckPoke] byte edit rolledback: ' . string(l:poke_ctx)
    else
      " Byte edit was successful...
    endif
  else
    " Something is off. Just ignore for now...
  endif
endfunction

"------------------------------
" Commands and maps
"
function! s:MemvwrTdbgRefresh(use_gdb_comm)
  if empty(s:last_start_addr_hex_str) | return | endif
  " sentinel value [-2] to trigger MemvwrRestoreLastValidCursor(win_getid())
  let s:set_cursor_to_blob_idx = -2
  if !a:use_gdb_comm
    call s:MemvwrTdbgSetView(s:last_start_addr_hex_str, s:last_byte_count)
  else
    call s:MemvwrTdbgSetViewComm(s:last_start_addr_hex_str, s:last_byte_count)
  endif
endfunction

function! s:MemvwrTdbgSetup()
  " Wire callback for Memvwr byte editing
  let g:Memvwr_edit_byte_cb = function('<SID>MemvwrTdbgPokeByte')

  command! -nargs=+ MemvwrTdbg        let s:set_cursor_to_blob_idx = 0   | call s:MemvwrTdbgSetView(<f-args>)
  command! -range=0 MemvwrTdbgThis    let s:set_cursor_to_blob_idx = 0   | call s:MemvwrTdbgSetView(s:GetVisualOrCursorArea(<range>), '1024')
  command! -range=0 MemvwrTdbgAround  let s:set_cursor_to_blob_idx = 512 | call s:MemvwrTdbgSetView(s:GetVisualOrCursorArea(<range>) . '-512', '1024')
  command!          MemvwrTdbgRefresh call s:MemvwrTdbgRefresh(0)

  " Check if it is possible to hook into the termdebug GDB/MI communication setup
  if exists('*TermDebugSendMICommand')
    command! -nargs=+ MemvwrTdbgComm        let s:set_cursor_to_blob_idx = 0   | call s:MemvwrTdbgSetViewComm(<f-args>)
    command! -range=0 MemvwrTdbgCommThis    let s:set_cursor_to_blob_idx = 0   | call s:MemvwrTdbgSetViewComm(s:GetVisualOrCursorArea(<range>), '1024')
    command! -range=0 MemvwrTdbgCommAround  let s:set_cursor_to_blob_idx = 512 | call s:MemvwrTdbgSetViewComm(s:GetVisualOrCursorArea(<range>) . '-512', '1024')
    command!          MemvwrTdbgCommRefresh call s:MemvwrTdbgRefresh(1)
  endif

  if exists('#User#MemvwrTdbgSetup')
    doautocmd <nomodeline> User MemvwrTdbgSetup
  endif
endfunction

function! s:MemvwrTdbgTearDown()
  " Remove callback for Memvwr byte editing
  unlet! g:Memvwr_edit_byte_cb
  let s:poke_entries = {}

  delcommand MemvwrTdbg
  delcommand MemvwrTdbgThis
  delcommand MemvwrTdbgAround
  delcommand MemvwrTdbgRefresh

  if exists(':MemvwrTdbgComm')
    delcommand MemvwrTdbgComm
    delcommand MemvwrTdbgCommThis
    delcommand MemvwrTdbgCommAround
    delcommand MemvwrTdbgCommRefresh
  endif

  if exists('#User#MemvwrTdbgTearDown')
    doautocmd <nomodeline> User MemvwrTdbgTearDown
  endif
endfunction

augroup MemvwrTdbgAUG
  autocmd!
  autocmd User TermdebugStartPost call s:MemvwrTdbgSetup()
  autocmd User TermdebugStopPre   call s:MemvwrTdbgTearDown()
augroup END


" Return a string with the last visual selection or the under-the-cursor area.
" Example command using <range> to dynamically pass an expression to a function:
"   > command! -range=0 ThisExpr call FuncExpectingExpr(GetVisualOrCursorArea(<range>))
"   > :ThisExpr        | under the cursor
"   > :'<,'>ThisExpr   | last visual selection
"   > :64ThisExpr      | also last visual selection (the default -range=0 is used like a flag)
" NOTE: see `:help gv` - the unnamed register (@") is used to store the visual selection area.
function! s:GetVisualOrCursorArea(range)
  let l:area = ''
  if a:range == 0
    " Assume Normal mode
    let l:area = expand('<cword>')
  else
    " Assume Visual mode
    silent normal! gv""y
    let l:area = trim(@")
  endif
  return tr(l:area, "\n", ' ')
endfunction
