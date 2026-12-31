" Plugin:      Memvwr
" Author:      J. Paulo Seibt <jpseibt@gmail.com>
" Created:     2026 Aug 10
" License:     MIT (https://opensource.org/license/mit/)
" Last Change: 2026 Dec 31

" ~ naz: started as part of my personal vimrc to be used as a dedicated
"        memory viewer window for termdebug, inspired by the one present
"        in the raddbg and the termdebug disassembly window.
"        First draft and commits for reference:
"        [2026-08-10] First: https://github.com/jpseibt/nazfig_repo/commits/2fe1eac
"        [2026-08-18] Last:  https://github.com/jpseibt/nazfig_repo/commits/547a72b

if exists('g:loaded_memvwr') | finish | endif
let g:loaded_memvwr = 1

"------------------------------
" Debug
"
let s:debug = 0

"============================================================
" Memory Viewer (Memvwr)
"============================================================
" TODO notes:
" [x] strip leading zeros or prefix from addresses (option).
" [ ] width change (option: grouping bytes).
"  ^- NOTE: maybe should keep things simple and focus on having all aspects
"           of individual bytes representation and operations predictable.
" [ ] make reformat commands/function smarter, without redoing all the work
"     or generating all the fields again, based on the option. Like changing
"     the address style by editing the buffer lines, but only acting on the
"     columns up to the bytes start column.
" [ ] maybe each field could be stored in a List (address, byte, ascii), their
"  ^  strings, that is, and track the cursor position and current byte number.
" NOTE: This could make it possible to go crazy like opening one window for each
"       field and keep track of the match highlight without relying on offsets
"       or exact column numbers (a coordinates struct?).
"    -> One possibility would be to allow the user to rearrange the field windows
"       as they see fit, or even customize the "master" window layout by removing
"       a field or having them split into different byte representations. The problem
"       is guaranteeing that the syntax highlighting would work as expected.
"    -> It would be nice to update or highlight only bytes that changed from a
"       previous visualization (step). Even crazier, diffing two views, or whatever.
" [x] reformat commands should save the cursor location (byte number under cursor)
" [x] edit values, both from bytes field or ascii preview.
" [x] create memvwr from file.
" [x] save to file.
" [o] add more information about analysed dump: expression, timestamp, ... (termdebug).
" [x] inspector for byte combinations (uint32_t, double, etc.), maybe with floating
"     windows, like :Eval command from termdebug. (look into `eval()`)
" [x] maybe an inspector field or window, if it is proven to not slow down cursor
"     movements and highlight matches.(?)
" [x] command to print byte number under the cursor, could also use floating win.
" [x] command to jump cursor to N'th byte: from start byte, from byte under the
"     cursor, N'th byte of current row, etc.
" [ ] maybe add a decimal representation style for addresses (byte count).
" [ ] visual mode could match-highlight the bytes selected.
" [x] select endianness.
" [o] clean integration with termdebug.
" [ ] be aware of the bits used by Vim's Number type (see `:help v:numbersize` and `:help Number`)
"  ^- NOTE: Without checking this, the inspector is half broken on systems where Number is a
"           32-bit signed int (the current inspector is assuming 64-bit).
" [x] look into making window positions more flexible (look into how winid is being handled).
" [ ] offset option for alignment, like the padding at the end of a view.
" [ ] pull a blob in chunks of N bytes instead of trying to format a huge view into the buffer.
" [ ] track view source/owner (file, raw blob, termdebug, etc.) to keep edit callbacks from miss-firing.

let s:memvwr_name          = '(MEMVWR)'
let s:memvwr_bufnr         = -1
let s:memvwr_winid         = 0
let s:memvwr_blob          = 0z
let s:memvwr_blob_len      = 0
let s:memvwr_timestamp     = '__:__:__'
let s:memvwr_start_addr    = 0x0
let s:memvwr_bytes_per_row = 16
let s:memvwr_fmt           = 'hex'
let s:memvwr_fmt_base      = 16
let s:memvwr_fmt_width     = 2 "ff a8 8b " (width without separator ' ')

"------------------------------
" UI & Layout
"
" winbar is used to display the header on Neovim, but the statusline is used on Vim (so it's a footer -_-)
let s:memvwr_addr_style       = 2
let s:memvwr_addr_label_cache = 'MEMVWR     Address'
let s:memvwr_header_str       = 'MEMVWR     Address   0  1  2  3  4  5  6  7  8  9  A  B  C  D  E  F            ASCII'
                                "0x0000555555556004: 62 72 65 61 6b 00 63 61 73 65 00 63 68 61 72 00  break.case.char.
                                "BPR:16              |                                                |
                                "FMT:hex        col:21                                           col:70
                                "ADDR_STYLE:0
                                "           0: full 8 bytes, with '0x' prefix
                                "           1: full 8 bytes, without prefix
                                "           2: strip leading zeros (from stop address), always with '0x' prefix
                                "           3: strip leading zeros (from stop address), without prefix (len > 2)
                                "           NOTE: a minimum of 4 digits will be used for both styles 2 and 3, but
                                "                 if the stop address is <= 2 digits long, it will have the prefix.
let s:memvwr_column_bytes     = 21
let s:memvwr_column_ascii     = 70
let s:memvwr_format_str_addr  = '0x%16x'
let s:memvwr_format_str_bytes = '%02x'
let s:memvwr_cursor_line      = line('.')
let s:memvwr_cursor_col       = col('.')
let s:memvwr_cursor_is_valid  = 0
let s:memvwr_cursor_blob_idx  = -1
let s:memvwr_cursor_match_col = -1
let s:memvwr_cursor_match_len = -1

let s:memvwr_last_valid_cursor_blob_idx = 0
let s:memvwr_byte_jump = 0

let s:save_showmode = 1

"------------------------------
" Data visualization & Pop-up Windows
"
let s:memvwr_is_little_endian = 1
let s:memvwr_endianness_label = ['Big-Endian', 'Little-Endian']
let s:memvwr_inspector_timer  = 0

let s:memvwr_info_win_name  = '(MEMVWR -INFO WINDOW-)'
let s:memvwr_info_win_bufnr = -1
let s:memvwr_info_win_winid = 0

let s:memvwr_popup_info_name  = '(MEMVWR -INFO-)'
let s:memvwr_popup_info_bufnr = -1
let s:memvwr_popup_info_winid = 0

let s:memvwr_popup_inspector_name  = '(MEMVWR -INSPECTOR-)'
let s:memvwr_popup_inspector_bufnr = -1
let s:memvwr_popup_inspector_winid = 0

let s:f32_sign     = 0
let s:f32_exponent = 0
let s:f32_mantissa = 0
let s:f32_type     = '_' " [Normal, Infinity, NaN, Zero, Subnormal]
let s:f64_sign     = 0
let s:f64_exponent = 0
let s:f64_mantissa = 0
let s:f64_type     = '_' " [Normal, Infinity, NaN, Zero, Subnormal]

"------------------------------
" Editing the blob
"
let s:memvwr_edited_byte_info     = []
let s:memvwr_edited_byte_prev_val = -1

let s:memvwr_edit_mode_info = []
let s:memvwr_edit_mode_prev_bufline = ''

let s:VALID_CHARS = {
      \   '16': '0123456789ABCDEFabcdef',
      \   '10': '0123456789',
      \   '8':  '01234567',
      \   '2':  '01'
      \ }


"==================================================
" Creation and Setup (buffer / window)
"==================================================
" Return an existing window displaying a:bufnr, preferring the current tab (0 if none exists)
function! s:MemvwrFindWinid(bufnr, preferred_winid=0)
  if a:bufnr <= 0 || !bufexists(a:bufnr) | return 0 | endif
  if bufnr('%') == a:bufnr | return win_getid() | endif
  if a:preferred_winid > 0
    let l:winnr = win_id2win(a:preferred_winid)
    if l:winnr > 0 && winbufnr(l:winnr) == a:bufnr
      return a:preferred_winid
    endif
  endif
  let l:winids = win_findbuf(a:bufnr)
  for l:wid in l:winids
    if win_id2win(l:wid) > 0 | return l:wid | endif
  endfor
  return empty(l:winids) ? 0 : l:winids[0]
endfunction

function! s:MemvwrTargetWinid()
  return s:MemvwrFindWinid(s:memvwr_bufnr, s:memvwr_winid)
endfunction

function! s:MemvwrInfoWinTargetWinid()
  return s:MemvwrFindWinid(s:memvwr_info_win_bufnr, s:memvwr_info_win_winid)
endfunction

" Buffer-local setup: run once when the (MEMVWR) buffer is created
function! s:MemvwrSetupBuf()
  setlocal filetype=memvwr
  setlocal syntax=memvwr
  setlocal noswapfile
  setlocal buftype=nofile
  setlocal bufhidden=hide
  setlocal modifiable
  setlocal matchpairs=

  augroup MemvwrWinAUG
    autocmd! * <buffer>
    autocmd BufWinEnter <buffer> call s:MemvwrSetupWin()
    autocmd BufWinLeave <buffer> call s:MemvwrRestoreWin()
    autocmd WinEnter    <buffer> call s:MemvwrUIUpdate()
  augroup END
endfunction

" Window-local setup: snapshot original options once per window, then apply Memvwr ones
function! s:MemvwrSetupWin()
  if s:memvwr_bufnr <= 0 || bufnr('%') != s:memvwr_bufnr | return | endif

  if !exists('w:memvwr_saved_opts')
    let w:memvwr_saved_opts = {
          \   'wrap':           &l:wrap
          \ , 'number':         &l:number
          \ , 'relativenumber': &l:relativenumber
          \ , 'signcolumn':     &l:signcolumn
          \ , 'header_opt':     has('nvim') ? &l:winbar : &l:statusline
          \ }
  endif

  let &l:wrap           = 0
  let &l:number         = 1
  let &l:relativenumber = 0
  let &l:signcolumn     = 'no'
  if has('nvim')
    let &l:winbar = '%!MemvwrHeaderSlice()'
  else
    let &l:statusline = '%!MemvwrHeaderSlice()'
  endif

  call s:MemvwrUIUpdate()
endfunction

" Restore original window-local options when (MEMVWR) leaves a window
function! s:MemvwrRestoreWin()
  " Guard against :only or closing a non-current window
  if bufnr('%') != str2nr(expand('<abuf>')) | return | endif
  if !exists('w:memvwr_saved_opts') | return | endif

  let &l:wrap           = w:memvwr_saved_opts.wrap
  let &l:number         = w:memvwr_saved_opts.number
  let &l:relativenumber = w:memvwr_saved_opts.relativenumber
  let &l:signcolumn     = w:memvwr_saved_opts.signcolumn
  if has('nvim')
    let &l:winbar = w:memvwr_saved_opts.header_opt
  else
    let &l:statusline = w:memvwr_saved_opts.header_opt
  endif

  unlet! w:memvwr_saved_opts
endfunction

" Create and setup buffer/window variables, or goto an existing Memvwr window
function! s:MemvwrOpen(mod='rightbelow')
  if s:memvwr_bufnr > 0 && bufexists(s:memvwr_bufnr)
    let l:target = s:MemvwrTargetWinid()
    if l:target > 0
      if l:target != win_getid()
        call win_gotoid(l:target)
      endif
      let s:memvwr_winid = l:target
      return
    endif

    " Buffer exists but is hidden: reopen directly without leaking a [No Name] buffer
    execute a:mod . ' split | buffer ' . s:memvwr_bufnr
    let s:memvwr_winid = win_getid()
    return
  endif

  execute a:mod . ' new'
  execute 'silent file ' . fnameescape(s:memvwr_name)
  let s:memvwr_bufnr = bufnr('%')
  let s:memvwr_winid = win_getid()
  call s:MemvwrSetupBuf()
  call s:MemvwrSetupWin()
  echomsg '[s:MemvwrOpen] New buffer [' . s:memvwr_bufnr . '] assigned to ' . s:memvwr_name
endfunction

" Format field column headers. Example of 16 bytes per row in 'hex' format, style 0:
"MEMVWR     Address   0  1  2  3  4  5  6  7  8  9  A  B  C  D  E  F             ASCII
"0x0000555555556004: 62 72 65 61 6b 00 63 61 73 65 00 63 68 61 72 00  break.case.char.
" TODO: consider moving to the UpdateLayout() body, if it ends up staying with this
"       simple and straight forward format, since the cache is already being constructed
"       there, along with the BPR update, and this function depends on both.
function! s:MemvwrUpdateHeaderString()
  let l:header_str = s:memvwr_addr_label_cache . ' '

  for l:byte_field in range(s:memvwr_bytes_per_row)
    let l:header_str .= printf(" %*X", s:memvwr_fmt_width, l:byte_field)
  endfor

  let l:header_str .= printf('  %*s  %s', s:memvwr_bytes_per_row, 'ASCII', s:memvwr_timestamp)

  let s:memvwr_header_str = l:header_str
endfunction

" NOTE: look `:help statusline`, `:help winbar`, `:help winsaveview()`,
"       `:help winwidth()`, and `:help getwininfo()`.
" Evaluate padding required for line numbers, folds, etc., and slice viewport
" horizontal scroll offset.
function! MemvwrHeaderSlice()
  let l:winid = g:statusline_winid
  if l:winid <= 0 | return '' | endif

  let l:wininfo = getwininfo(l:winid)
  if empty(l:wininfo) | return '' | endif

  let l:info = l:wininfo[0]
  if l:info.bufnr != s:memvwr_bufnr | return '' | endif

  let l:padding = repeat(' ', l:info.textoff)
  " Assumes s:memvwr_header_str is pure ASCII (byte index == display column).
  let l:sliced = s:memvwr_header_str[l:info.leftcol:]
  let l:header = l:padding . l:sliced
  " Append `%<` to truncate the line at the end if too long
  return l:header . '%<'
endfunction

" Construct format and header strings, and update the start columns for the
" bytes and ASCII fields, based on the address style and byte representation fmt.
function! s:MemvwrUpdateLayout()
  let l:addr_format_str  = ''
  let l:bytes_format_str = ''

  "------------------------------
  " Address format string and address label cache
  " (see -UI & Layout- for address style reference)
  "
  if s:memvwr_addr_style > 3
    echomsg '[s:MemvwrUpdateLayout] Invalid ADDR_STYLE "' . s:memvwr_addr_style . '". Using default 0.'
    let s:memvwr_addr_style = 0
  endif

  if s:memvwr_addr_style == 0
    let l:addr_format_str = '0x%016x:'
  elseif s:memvwr_addr_style == 1
    let l:addr_format_str = '%016x:'
  else " style 2 or 3
    let l:len_stop_addr = strlen(printf("%x", s:memvwr_start_addr + s:memvwr_blob_len))
    if s:memvwr_addr_style == 2
      if l:len_stop_addr < 2 | let l:len_stop_addr = 2 | endif
      let l:addr_format_str = '0x'
    elseif l:len_stop_addr < 4
      " style 3
      let l:len_stop_addr = 4
    endif
    let l:addr_format_str .= '%0' . l:len_stop_addr . 'x:'
  endif

  " Pick address label based on available columns
  " 18+: 'MEMVWR      Address', 16+: 'MEMVWR   Address', 7+: 'Address', 4+: 'Addr', or nothing
  "
  let l:len_addr_label = strlen(printf(l:addr_format_str, ' ')) - 1 " minus ':'
  let l:addr_label = (l:len_addr_label >= 18) ? 'MEMVWR     Address'
                 \ : (l:len_addr_label >= 16) ? 'MEMVWR   Address'
                 \ : (l:len_addr_label >= 7)  ? 'Address'
                 \ : (l:len_addr_label >= 4)  ? 'Addr'
                 \ :                            ' '
  let s:memvwr_addr_label_cache = printf("%*s", l:len_addr_label, l:addr_label)

  "------------------------------
  " Bytes format string
  "
  if s:memvwr_fmt == 'x' || s:memvwr_fmt == 'hex'
    let l:bytes_format_str = '%02x'
    let s:memvwr_fmt_base  = 16
    let s:memvwr_fmt_width = 2
  elseif s:memvwr_fmt == 'b' || s:memvwr_fmt == 'bin'
    let l:bytes_format_str = '%08b'
    let s:memvwr_fmt_base  = 2
    let s:memvwr_fmt_width = 8
  elseif s:memvwr_fmt == 'd' || s:memvwr_fmt == 'dec'
    let l:bytes_format_str = '%3d'
    let s:memvwr_fmt_base  = 10
    let s:memvwr_fmt_width = 3
  elseif s:memvwr_fmt == 'o' || s:memvwr_fmt == 'oct'
    let l:bytes_format_str = '%3o'
    let s:memvwr_fmt_base  = 8
    let s:memvwr_fmt_width = 3
  else
    echomsg '[s:MemvwrUpdateLayout] Invalid FMT "' . s:memvwr_fmt . '". Using hex as fallback.'
    let s:memvwr_fmt       = 'hex'
    let l:bytes_format_str = '%02x'
    let s:memvwr_fmt_base  = 16
    let s:memvwr_fmt_width = 2
  endif

  " Update format strings, bytes and ASCII preview start column
  let s:memvwr_column_bytes = strlen(printf(l:addr_format_str, ' ')) + 2 " plus ': ' length
  let s:memvwr_column_ascii = s:memvwr_column_bytes + s:memvwr_bytes_per_row * (s:memvwr_fmt_width + 1) + 1
  let s:memvwr_format_str_addr  = l:addr_format_str
  let s:memvwr_format_str_bytes = l:bytes_format_str

  call s:MemvwrUpdateHeaderString()
endfunction


"============================================================
" UI & Dynamic state
"============================================================
function! s:MemvwrUIUpdate()
  if s:memvwr_bufnr > 0 && bufnr('%') == s:memvwr_bufnr
    let s:memvwr_winid = win_getid()
    call s:MemvwrUpdateCursorState()
    call s:MemvwrCursorMatchByteAndASCII()

    if s:memvwr_inspector_timer == 0 && (s:memvwr_popup_inspector_bufnr > 0 || (s:memvwr_info_win_bufnr > 0 && !empty(win_findbuf(s:memvwr_info_win_bufnr))))
      let s:memvwr_inspector_timer = timer_start(0, function('<SID>MemvwrInspectorFlush'))
    endif
  endif
endfunction

function! s:MemvwrInspectorFlush(timer_id)
  let s:memvwr_inspector_timer = 0
  call s:MemvwrInfoWinUpdate()
  call s:MemvwrPopupInspectorUpdate()
endfunction

" Invalid cursor positions: - the last line in the buffer
"                           - between the address field columns
"                           - separator column
function! s:MemvwrUpdateCursorState()
  let s:memvwr_cursor_line      = line('.')
  let s:memvwr_cursor_col       = col('.')
  let s:memvwr_cursor_is_valid  = 0
  let s:memvwr_cursor_blob_idx  = -1
  let s:memvwr_cursor_match_col = -1
  let s:memvwr_cursor_match_len = -1

  if   s:memvwr_blob_len > 0
  \ && s:memvwr_cursor_line != line('$')
  \ && s:memvwr_cursor_col >= s:memvwr_column_bytes
  \ && s:memvwr_cursor_col != s:memvwr_column_ascii - 1

    " Real width of bytes -> format width plus separator len (23.69.6e.)
    let l:fmt_width_plus_sep = s:memvwr_fmt_width + 1
    if s:memvwr_cursor_col < s:memvwr_column_ascii
      " Cursor inside the bytes field
      let x = s:memvwr_cursor_col - s:memvwr_column_bytes
      let l:row_byte_number = x / l:fmt_width_plus_sep

      " Check if the cursor didn't land on a separator
      if (x + 1) / l:fmt_width_plus_sep == l:row_byte_number
        let l:blob_idx = s:memvwr_bytes_per_row * (s:memvwr_cursor_line - 1) + l:row_byte_number
        if l:blob_idx < s:memvwr_blob_len
          let s:memvwr_cursor_is_valid  = 1
          let s:memvwr_cursor_blob_idx  = l:blob_idx
          let s:memvwr_cursor_match_col = s:memvwr_column_ascii + l:row_byte_number
          let s:memvwr_cursor_match_len = 1
          let s:memvwr_last_valid_cursor_blob_idx = l:blob_idx
        endif
      endif
    else
      " Cursor inside the ASCII preview field
      let l:row_byte_number = s:memvwr_cursor_col - s:memvwr_column_ascii
      let l:blob_idx = s:memvwr_bytes_per_row * (s:memvwr_cursor_line - 1) + l:row_byte_number
      if l:blob_idx < s:memvwr_blob_len
        let s:memvwr_cursor_is_valid  = 1
        let s:memvwr_cursor_blob_idx  = l:blob_idx
        let s:memvwr_cursor_match_col = s:memvwr_column_bytes + l:row_byte_number * l:fmt_width_plus_sep
        let s:memvwr_cursor_match_len = s:memvwr_fmt_width
        let s:memvwr_last_valid_cursor_blob_idx = l:blob_idx
      endif
    endif
  endif
endfunction

" Hightlight current cursor column and match columns
" NOTE: see `:help matchaddpos()`
function! s:MemvwrCursorMatchByteAndASCII()
  call clearmatches()
  if s:memvwr_cursor_is_valid
    call matchaddpos('MatchParen', [[s:memvwr_cursor_line, s:memvwr_cursor_col, 1]])
    call matchaddpos('MatchParen', [[s:memvwr_cursor_line, s:memvwr_cursor_match_col, s:memvwr_cursor_match_len]])
  endif
endfunction

function! s:MemvwrSetCursorToMatch()
  if s:memvwr_bufnr > 0 && bufnr('%') == s:memvwr_bufnr && s:memvwr_cursor_is_valid
    call cursor(s:memvwr_cursor_line, s:memvwr_cursor_match_col)
  endif
endfunction

function! s:MemvwrByteJumpStep(delta)
  let l:byte_info = MemvwrGetByteInfo(s:memvwr_last_valid_cursor_blob_idx + a:delta)
  if !empty(l:byte_info)
    call cursor(l:byte_info[1], l:byte_info[2])
  endif
endfunction

function! s:MemvwrByteJumpToggle()
  if s:memvwr_byte_jump == 0
    let s:memvwr_byte_jump = 1
    let l:byte_info = MemvwrGetByteInfo(s:memvwr_last_valid_cursor_blob_idx)
    call cursor(l:byte_info[1], l:byte_info[2])
    nnoremap <silent> <buffer> h     <Cmd>call <SID>MemvwrByteJumpStep(-v:count1)<CR>
    nnoremap <silent> <buffer> l     <Cmd>call <SID>MemvwrByteJumpStep(v:count1)<CR>
    nnoremap <silent> <buffer> <Esc> <Cmd>call <SID>MemvwrByteJumpToggle()<CR>
    echohl ModeMsg | echo '-- BYTE JUMP --' | echohl None
  else
    let s:memvwr_byte_jump = 0
    silent! nunmap <buffer> h
    silent! nunmap <buffer> l
    silent! nunmap <buffer> <Esc>
    echohl ModeMsg | echo '-- NORMAL --' | echohl None
  endif
endfunction


"------------------------------
" Data visualization & Pop-up windows
" TODO: be smarter about popup position when there's no
"       room for it on the window
"
" Buffer-local setup: run once when (MEMVWR -INFO WINDOW-) is created
function! s:MemvwrInfoWinSetupBuf()
  setlocal filetype=memvwr_info
  setlocal syntax=memvwr_info
  setlocal noswapfile
  setlocal buftype=nofile
  setlocal bufhidden=hide
  setlocal modifiable

  augroup MemvwrInfoWinAUG
    autocmd! * <buffer>
    autocmd BufWinEnter <buffer> call s:MemvwrInfoWinSetupWin()
    autocmd BufWinLeave <buffer> call s:MemvwrInfoWinRestoreWin()
    autocmd WinEnter    <buffer> let s:memvwr_info_win_winid = win_getid()
  augroup END
endfunction

" Window-local setup: snapshot original options once per window, then apply info window ones
function! s:MemvwrInfoWinSetupWin()
  if s:memvwr_info_win_bufnr <= 0 || bufnr('%') != s:memvwr_info_win_bufnr | return | endif

  if !exists('w:memvwr_info_win_saved_opts')
    let w:memvwr_info_win_saved_opts = {
          \   'wrap':           &l:wrap
          \ , 'number':         &l:number
          \ , 'relativenumber': &l:relativenumber
          \ , 'signcolumn':     &l:signcolumn
          \ }
  endif

  let &l:wrap           = 0
  let &l:number         = 0
  let &l:relativenumber = 0
  let &l:signcolumn     = 'no'
  let s:memvwr_info_win_winid = win_getid()

  call s:MemvwrInfoWinUpdate()
endfunction

" Restore original window-local options when (MEMVWR -INFO WINDOW-) leaves a window
function! s:MemvwrInfoWinRestoreWin()
  " Guard against :only or closing a non-current window
  if bufnr('%') != str2nr(expand('<abuf>')) | return | endif
  if !exists('w:memvwr_info_win_saved_opts') | return | endif

  let &l:wrap           = w:memvwr_info_win_saved_opts.wrap
  let &l:number         = w:memvwr_info_win_saved_opts.number
  let &l:relativenumber = w:memvwr_info_win_saved_opts.relativenumber
  let &l:signcolumn     = w:memvwr_info_win_saved_opts.signcolumn

  unlet! w:memvwr_info_win_saved_opts
endfunction

" Create and setup buffer/window variables, or goto Memvwr's info window
function! s:MemvwrInfoWinOpen()
  if s:memvwr_info_win_bufnr > 0 && bufexists(s:memvwr_info_win_bufnr)
    let l:target = s:MemvwrInfoWinTargetWinid()
    if l:target > 0
      if l:target != win_getid()
        call win_gotoid(l:target)
      endif
      let s:memvwr_info_win_winid = l:target
      return
    endif

    " Reopen hidden buffer beside (MEMVWR)
    call s:MemvwrOpen()
    execute 'rightbelow vertical split | buffer ' . s:memvwr_info_win_bufnr
    vertical resize 68
    let s:memvwr_info_win_winid = win_getid()

    call clearmatches()
    call s:MemvwrOpen()
    return
  endif

  call s:MemvwrOpen()
  execute 'rightbelow vertical new'
  vertical resize 68
  execute 'silent file ' . fnameescape(s:memvwr_info_win_name)
  let s:memvwr_info_win_bufnr = bufnr('%')
  let s:memvwr_info_win_winid = win_getid()
  call s:MemvwrInfoWinSetupBuf()
  call s:MemvwrInfoWinSetupWin()
  echomsg '[s:MemvwrInfoWinOpen] New buffer [' . s:memvwr_info_win_bufnr . '] assigned to ' . s:memvwr_info_win_name

  call clearmatches()
  call s:MemvwrOpen()
endfunction

function! s:MemvwrInfoWinUpdate()
  if s:memvwr_info_win_bufnr > 0 && bufexists(s:memvwr_info_win_bufnr) && !empty(win_findbuf(s:memvwr_info_win_bufnr))
    let l:lines = []

    if s:memvwr_cursor_is_valid
      let l:byte = s:memvwr_blob[s:memvwr_cursor_blob_idx]
      let l:ascii_char = (l:byte >= 32 && l:byte <= 126) ? printf("'%c'", l:byte) : 'N/P'

      " 32-bit floating point number string parsing
      let l:float32_str = printf("%f", s:InspectFloat32(s:memvwr_cursor_blob_idx, s:memvwr_is_little_endian))

      if s:f32_type != 'Normal'
        if s:f32_type == 'Subnormal' || s:f32_type == 'Zero'
          let l:float32_str .= ' (' . s:f32_type . ')'
        else
          if s:f32_type == 'Infinity'
            let l:float32_str = (s:f32_sign > 0) ? '-' : '+'
          else
            let l:float32_str = ''
          endif
          let l:float32_str .= s:f32_type
        endif
      endif

      " 64-bit floating point number string parsing
      let l:float64_str = printf("%f", s:InspectFloat64(s:memvwr_cursor_blob_idx, s:memvwr_is_little_endian))

      if s:f64_type != 'Normal'
        if s:f64_type == 'Subnormal' || s:f64_type == 'Zero'
          let l:float64_str .= ' (' . s:f64_type . ')'
        else
          if s:f64_type == 'Infinity'
            let l:float64_str = (s:f64_sign > 0) ? '-' : '+'
          else
            let l:float64_str = ''
          endif
          let l:float64_str .= s:f64_type
        endif
      endif

      let l:uint8_val  = s:InspectUint8(s:memvwr_cursor_blob_idx)
      let l:int8_val   = s:InspectInt8(s:memvwr_cursor_blob_idx)
      let l:uint16_val = s:InspectUint16(s:memvwr_cursor_blob_idx, s:memvwr_is_little_endian)
      let l:int16_val  = s:InspectInt16(s:memvwr_cursor_blob_idx, s:memvwr_is_little_endian)
      let l:uint32_val = s:InspectUint32(s:memvwr_cursor_blob_idx, s:memvwr_is_little_endian)
      let l:int32_val  = s:InspectInt32(s:memvwr_cursor_blob_idx, s:memvwr_is_little_endian)
      let l:uint64_val = s:InspectUint64(s:memvwr_cursor_blob_idx, s:memvwr_is_little_endian)
      let l:int64_val  = s:InspectInt64(s:memvwr_cursor_blob_idx, s:memvwr_is_little_endian)

      call extend(l:lines, [
             \   printf("=> Byte @ 0x%x (idx: %d)", s:memvwr_start_addr + s:memvwr_cursor_blob_idx, s:memvwr_cursor_blob_idx)
             \ , printf("   |  hex: %2X | oct: %3o | dec: %3d | bin: %08b | ascii: %3s", l:byte, l:byte, l:byte, l:byte, l:ascii_char)
             \ ,        '  # ' . s:memvwr_endianness_label[s:memvwr_is_little_endian] . ' [S: swap endianness]'
             \ , printf("  uint8:  %u", l:uint8_val)
             \ , printf("  int8:   %d", l:int8_val)
             \ , printf("  uint16: %-20u (0x%04X)", l:uint16_val, l:uint16_val)
             \ , printf("  int16:  %d", l:int16_val)
             \ , printf("  uint32: %-20u (0x%08X)", l:uint32_val, l:uint32_val)
             \ , printf("  int32:  %d", l:int32_val)
             \ , printf("  uint64: %-20u (0x%016X)", l:uint64_val, l:uint64_val)
             \ , printf("  int64:  %d", l:int64_val)
             \ , printf("  f32:    %s", l:float32_str)
             \ , printf("  |  sign:     %s", s:f32_sign)
             \ , printf("  |  exponent: %08b (0x%02X)", s:f32_exponent, s:f32_exponent)
             \ , printf("  |  mantissa: %023b (0x%06X)", s:f32_mantissa, s:f32_mantissa)
             \ , printf("  |  type:     %s", s:f32_type)
             \ , printf("  f64:    %s", l:float64_str)
             \ , printf("  |  sign:     %s", s:f64_sign)
             \ , printf("  |  exponent: %011b (0x%03X)", s:f64_exponent, s:f64_exponent)
             \ , printf("  |  mantissa: %052b (0x%013X)", s:f64_mantissa, s:f64_mantissa)
             \ , printf("  |  type:     %s", s:f64_type)
             \ ])
    endif

    call extend(l:lines, [
           \          '=> Layout'
           \ , printf("  TIMESTAMP:  %s", s:memvwr_timestamp)
           \ , printf("  START:      %x", s:memvwr_start_addr)
           \ , printf("  BYTES:      %d", s:memvwr_blob_len)
           \ , printf("  BPR:        %d", s:memvwr_bytes_per_row)
           \ , printf("  FMT:        %s", s:memvwr_fmt)
           \ , printf("  ADDR_STYLE: %d", s:memvwr_addr_style)
           \ ,        '=> Hotkeys'
           \ ,        '  [%] jump to cursor match'
           \ ,        '  [i] toggle inspector pop-up'
           \ ,        '  [I] open info pop-up'
           \ ,        '  [J] toggle byte jump mode'
           \ ,        '  [K] open this window (info)'
           \ ,        '  [r] edit byte mode'
           \ ,        '  [S] swap endianness'
           \ ,        '  [u] toggle last edited byte'
           \ ])

    if s:debug != 0
      call extend(l:lines, ['=> Debug State'])
      call extend(l:lines, s:MemvwrStateStr())
    endif

    " Overwrite in place and trim trailing lines to preserve scroll views across splits
    call setbufline(s:memvwr_info_win_bufnr, 1, l:lines)
    let l:new_len = len(l:lines)
    let l:buf_len = getbufinfo(s:memvwr_info_win_bufnr)[0].linecount
    if l:buf_len > l:new_len
      silent call deletebufline(s:memvwr_info_win_bufnr, l:new_len + 1, '$')
    endif
  endif
endfunction

" Relevant highlight groups:
" Vim:
"      hi Pmenu
"      hi PmenuSel
" Nvim: (see `:help nvim_open_win()` > Parameters)
"      hi NormalFloat
"      hi FloatBorder
"      hi FloatTitle

" See `:help popup_create-arguments`
function! s:MemvwrPopupOpenInfo()
  if s:memvwr_popup_info_winid > 0
    echomsg '[s:MemvwrPopupOpenInfo] A buffer [' . s:memvwr_popup_info_bufnr . '] assigned to ' . s:memvwr_popup_info_name . ' already exists'
    return
  endif

  let s:memvwr_popup_info_bufnr = bufadd(s:memvwr_popup_info_name)
  call bufload(s:memvwr_popup_info_bufnr)
  call setbufvar(s:memvwr_popup_info_bufnr, '&buftype', 'nofile')
  call setbufvar(s:memvwr_popup_info_bufnr, '&bufhidden', 'hide')
  call setbufvar(s:memvwr_popup_info_bufnr, '&swapfile', 0)
  call setbufvar(s:memvwr_popup_info_bufnr, '&undolevels', -1)
  call setbufvar(s:memvwr_popup_info_bufnr, '&filetype', 'memvwr_info')

  " See `:help list` and `:help extend()`
  let l:info_lines = []

  if s:memvwr_cursor_is_valid
    let l:byte = s:memvwr_blob[s:memvwr_cursor_blob_idx]
    let l:ascii_char = (l:byte >= 32 && l:byte <= 126) ? printf("'%c'", l:byte) : 'N/P'

    call extend(l:info_lines, [
           \   printf("=> Byte @ 0x%x", s:memvwr_start_addr + s:memvwr_cursor_blob_idx)
           \ , printf("  idx:        %d", s:memvwr_cursor_blob_idx)
           \ , printf("  hex:        %02X", l:byte)
           \ , printf("  oct:        %03o", l:byte)
           \ , printf("  dec:        %d", l:byte)
           \ , printf("  bin:        %08b", l:byte)
           \ ,        '  ascii:      ' . l:ascii_char
           \ ])
  endif

  let l:start_addr_indent = 5
  let i = s:memvwr_start_addr
  while i > 0xffffffffffffff
    let i = MemvwrShiftRight(i, 4)
    let l:start_addr_indent -= 1
  endwhile

  call extend(l:info_lines, [
         \          '=> Layout'
         \ , printf("  TIMESTAMP:  %s", s:memvwr_timestamp)
         \ , printf("  START: %s%x", repeat(' ', l:start_addr_indent), s:memvwr_start_addr)
         \ , printf("  BYTES:      %d", s:memvwr_blob_len)
         \ , printf("  BPR:        %d", s:memvwr_bytes_per_row)
         \ , printf("  FMT:        %s", s:memvwr_fmt)
         \ , printf("  ADDR_STYLE: %d", s:memvwr_addr_style)
         \ ,        '=> Hotkeys'
         \ ,        '  [%] jump to cursor match'
         \ ,        '  [i] toggle inspector pop-up'
         \ ,        '  [I] open this info pop-up'
         \ ,        '  [J] toggle byte jump mode'
         \ ,        '  [K] open info window'
         \ ,        '  [r] edit byte mode'
         \ ,        '  [S] swap endianness'
         \ ,        '  [u] toggle last edited byte'
         \ ])

  silent call deletebufline(s:memvwr_popup_info_bufnr, 1, '$')
  call setbufline(s:memvwr_popup_info_bufnr, 1, l:info_lines)

  let l:popup_title = printf("[%d]%s", s:memvwr_popup_info_bufnr, s:memvwr_popup_info_name)

  if has('nvim')
    let l:win_width  = 29
    let l:win_height = len(l:info_lines) 
    let l:options = #{
          \   relative: 'cursor'
          \ , row: 1
          \ , col: 1
          \ , width: l:win_width
          \ , height: l:win_height
          \ , anchor: 'NW'
          \ , title: l:popup_title
          \ , border: [ "╔", "═" ,"╗", "║", "╝", "═", "╚", "║" ]
          \ , style: 'minimal'
          \ }
    let s:memvwr_popup_info_winid = nvim_open_win(s:memvwr_popup_info_bufnr, 0, l:options)

    " Hack something similar to Vim's `moved: 'any'` (see `:help autocmd-define`)
    augroup MemvwrNvimPopupMovedAny
      autocmd!
      autocmd CursorMoved,InsertEnter,WinLeave <buffer> ++once call MemvwrPopupCloseInfo()
    augroup END
  else
    let l:options = #{
          \   line: 'cursor+1'
          \ , col: 'cursor+1'
          \ , pos: 'topleft'
          \ , title: l:popup_title
          \ , padding: [0, 1, 0, 1]
          \ , border: []
          \ , moved: 'any'
          \ , callback: 'MemvwrPopupCloseInfo'
          \ }
    let s:memvwr_popup_info_winid = popup_create(s:memvwr_popup_info_bufnr, l:options)
  endif

  echomsg '[s:MemvwrPopupOpenInfo] New buffer [' . s:memvwr_popup_info_bufnr . '] assigned to ' . s:memvwr_popup_info_name
endfunction

" Also used as the callback
function! MemvwrPopupCloseInfo(id=0, result=-1)
  if s:memvwr_popup_info_bufnr > 0
    " Only call popup_close() if wasn't called via 'callback'
    if a:id == 0
      if has('nvim')
        call nvim_win_close(s:memvwr_popup_info_winid, 1)
        silent! autocmd! MemvwrNvimPopupMovedAny
      else
        call popup_close(s:memvwr_popup_info_winid)
      endif
    endif

    execute 'silent! bw! ' . s:memvwr_popup_info_bufnr
    let s:memvwr_popup_info_winid = 0
    let s:memvwr_popup_info_bufnr = -1
    echomsg '[MemvwrPopupCloseInfo] Closed buffer assigned to ' . s:memvwr_popup_info_name
  endif
endfunction

function! s:MemvwrPopupInspectorToggle()
  if s:memvwr_popup_inspector_bufnr > 0
    if has('nvim')
      call nvim_win_close(s:memvwr_popup_inspector_winid, 1)
    else
      call popup_close(s:memvwr_popup_inspector_winid)
    endif

    silent! autocmd! MemvwrPopupInspectorAutoClose
    execute 'silent! bw! ' . s:memvwr_popup_inspector_bufnr
    let s:memvwr_popup_inspector_winid = 0
    let s:memvwr_popup_inspector_bufnr = -1
    echomsg '[s:MemvwrPopupInspectorToggle] Closed buffer assigned to ' . s:memvwr_popup_inspector_name

  else
    let s:memvwr_popup_inspector_bufnr = bufadd(s:memvwr_popup_inspector_name)
    call bufload(s:memvwr_popup_inspector_bufnr)
    call setbufvar(s:memvwr_popup_inspector_bufnr, '&buftype', 'nofile')
    call setbufvar(s:memvwr_popup_inspector_bufnr, '&bufhidden', 'hide')
    call setbufvar(s:memvwr_popup_inspector_bufnr, '&swapfile', 0)
    call setbufvar(s:memvwr_popup_inspector_bufnr, '&undolevels', -1)
    call setbufvar(s:memvwr_popup_inspector_bufnr, '&filetype', 'memvwr_info')

    let l:popup_title = printf("[%d]%s", s:memvwr_popup_inspector_bufnr, s:memvwr_popup_inspector_name)

    if has('nvim')
      let l:win_width  = 31
      let l:win_height = (s:memvwr_cursor_is_valid) ? 12 : 1
      let l:options = #{
            \   relative: 'cursor'
            \ , row: 1
            \ , col: 1
            \ , width: l:win_width
            \ , height: l:win_height
            \ , anchor: 'NW'
            \ , title: l:popup_title
            \ , border: [ "╔", "═" ,"╗", "║", "╝", "═", "╚", "║" ]
            \ , style: 'minimal'
            \ }
      let s:memvwr_popup_inspector_winid = nvim_open_win(s:memvwr_popup_inspector_bufnr, 0, l:options)
    else
      let l:options = #{
            \   line: 'cursor+1'
            \ , col: 'cursor+1'
            \ , pos: 'topleft'
            \ , title: l:popup_title
            \ , padding: [0, 1, 0, 1]
            \ , border: []
            \ }
      let s:memvwr_popup_inspector_winid = popup_create(s:memvwr_popup_inspector_bufnr, l:options)
    endif

    augroup MemvwrPopupInspectorAutoClose
      autocmd!
      autocmd InsertEnter,WinClosed <buffer> ++once call s:MemvwrPopupInspectorToggle()
    augroup END

    echomsg '[s:MemvwrPopupInspectorToggle] New buffer [' . s:memvwr_popup_inspector_bufnr . '] assigned to ' . s:memvwr_popup_inspector_name
    call s:MemvwrPopupInspectorUpdate()
  endif
endfunction

function! s:MemvwrPopupInspectorUpdate()
  if s:memvwr_popup_inspector_bufnr > 0 && s:memvwr_bufnr > 0 && bufnr('%') == s:memvwr_bufnr
    let l:win_height = 12

    if s:memvwr_cursor_is_valid
      let l:inspector_lines = []

      call extend(l:inspector_lines, [
             \   printf("=> 0x%x", s:memvwr_start_addr + s:memvwr_cursor_blob_idx)
             \ ,        '  # ' . s:memvwr_endianness_label[s:memvwr_is_little_endian] . ' [S: swap]'
             \ , printf("  uint8:  %u", s:InspectUint8(s:memvwr_cursor_blob_idx))
             \ , printf("  int8:   %d", s:InspectInt8(s:memvwr_cursor_blob_idx))
             \ , printf("  uint16: %u", s:InspectUint16(s:memvwr_cursor_blob_idx, s:memvwr_is_little_endian))
             \ , printf("  int16:  %d", s:InspectInt16(s:memvwr_cursor_blob_idx, s:memvwr_is_little_endian))
             \ , printf("  uint32: %u", s:InspectUint32(s:memvwr_cursor_blob_idx, s:memvwr_is_little_endian))
             \ , printf("  int32:  %d", s:InspectInt32(s:memvwr_cursor_blob_idx, s:memvwr_is_little_endian))
             \ , printf("  uint64: %u", s:InspectUint64(s:memvwr_cursor_blob_idx, s:memvwr_is_little_endian))
             \ , printf("  int64:  %d", s:InspectInt64(s:memvwr_cursor_blob_idx, s:memvwr_is_little_endian))
             \ , printf("  f32:    %+1g", s:InspectFloat32(s:memvwr_cursor_blob_idx, s:memvwr_is_little_endian))
             \ , printf("  f64:    %+1g", s:InspectFloat64(s:memvwr_cursor_blob_idx, s:memvwr_is_little_endian))
             \ ])

    else
      call deletebufline(s:memvwr_popup_inspector_bufnr, 1, '$')
      let l:inspector_lines = ['=> NULL']
      let l:win_height      = 1
    endif

    if has('nvim')
      call nvim_win_set_config(s:memvwr_popup_inspector_winid, #{relative: 'cursor', row: 2, col: s:memvwr_fmt_width, height: l:win_height})
    else
      call popup_move(s:memvwr_popup_inspector_winid, #{line: 'cursor+2', col: 'cursor+'.s:memvwr_fmt_width})
    endif

    call setbufline(s:memvwr_popup_inspector_bufnr, 1, l:inspector_lines)
  endif
endfunction


"============================================================
" Utils
"============================================================
" Parse the input and return the absolute blob index. Return -1 for invalid input.
" Modes: 
"   Absolute | byte at blob index N (0 is the first byte)
"   Relative | offset N bytes from current or last valid byte under cursor (supports negative N)
"   Row Byte | row byte N of the cursor line (0 to bytes_per_row - 1)
" NOTE: the input can have a '+' or '-' prefix for Relative mode, and '|' prefix for Row Byte mode.
function! s:MemvwrResolveAbsBlobIdx(input)
  let l:result   = -1
  let l:blob_idx = -1

  if type(a:input) == v:t_number
    " Absolute mode
    let l:blob_idx = a:input
  else
    let l:in_str = type(a:input) == v:t_string ? a:input : string(a:input)
    if !empty(l:in_str)
      let l:blob_idx = -1

      if l:in_str[0] == '+' || l:in_str[0] == '-'
        " Relative mode
        let l:sign     = (l:in_str[0] == '-') ? -1 : 1
        let l:num_val  = MemvwrStr2Nr(l:in_str[1:]) * l:sign
        let l:blob_idx = s:memvwr_last_valid_cursor_blob_idx + l:num_val

      elseif l:in_str[0] == '|'
        " Row Byte mode
        let l:num_val  = MemvwrStr2Nr(l:in_str[1:])
        if l:num_val >= 0 && l:num_val < s:memvwr_bytes_per_row
          let l:blob_idx = (s:memvwr_cursor_line - 1) * s:memvwr_bytes_per_row + l:num_val
        endif

      else
        " Absolute mode
        let l:blob_idx = MemvwrStr2Nr(l:in_str)

      endif
    endif
  endif

  if l:blob_idx >= 0 && l:blob_idx < s:memvwr_blob_len
    let l:result = l:blob_idx
  endif

  return l:result
endfunction

" NOTE: Inspect...() functions assume the idx argument will not be less than 0
function! s:InspectUint8(idx)
  if a:idx + 1 > s:memvwr_blob_len | return -1 | endif

  return s:memvwr_blob[a:idx]
endfunction

function! s:InspectUint16(idx, little_endian)
  if a:idx + 2 > s:memvwr_blob_len | return -1 | endif

  let l:result = 0
  let l:byte0  = s:memvwr_blob[a:idx]
  let l:byte1  = s:memvwr_blob[a:idx + 1]

  if a:little_endian
    let l:result = l:byte0
    let l:result = or(l:result, MemvwrShiftLeft(l:byte1, 8))
  else
    let l:result = MemvwrShiftLeft(l:byte0, 8)
    let l:result = or(l:result, l:byte1)
  endif

  return l:result
endfunction

function! s:InspectUint32(idx, little_endian)
  if a:idx + 4 > s:memvwr_blob_len | return -1 | endif

  let l:result = 0
  let l:byte0  = s:memvwr_blob[a:idx]
  let l:byte1  = s:memvwr_blob[a:idx + 1]
  let l:byte2  = s:memvwr_blob[a:idx + 2]
  let l:byte3  = s:memvwr_blob[a:idx + 3]

  if a:little_endian
    let l:result = l:byte0
    let l:result = or(l:result, MemvwrShiftLeft(l:byte1, 8))
    let l:result = or(l:result, MemvwrShiftLeft(l:byte2, 16))
    let l:result = or(l:result, MemvwrShiftLeft(l:byte3, 24))
  else
    let l:result = MemvwrShiftLeft(l:byte0, 24)
    let l:result = or(l:result, MemvwrShiftLeft(l:byte1, 16))
    let l:result = or(l:result, MemvwrShiftLeft(l:byte2, 8))
    let l:result = or(l:result, l:byte3)
  endif

  return l:result
endfunction

function! s:InspectUint64(idx, little_endian)
  if a:idx + 8 > s:memvwr_blob_len | return -1 | endif

  " Separate into two 32-bit words
  let l:word0 = s:InspectUint32(a:idx, a:little_endian)
  let l:word1 = s:InspectUint32(a:idx + 4, a:little_endian)

  let l:lsb = 0
  let l:msb = 0
  if a:little_endian
    let l:lsb = l:word0
    let l:msb = l:word1
  else
    let l:lsb = l:word1
    let l:msb = l:word0
  endif

  return or(MemvwrShiftLeft(l:msb, 32), l:lsb)
endfunction

"------------------------------
" NOTE: see Hacker's Delight:
" -> Chapter 2-6 Sign Extension
"    ... assuming Vim's Number type is 64-bit signed

function! s:InspectInt8(idx)
  let l:result = s:InspectUint8(a:idx)
  if l:result == -1 | return -1 | endif

  return xor(l:result, 0x80) - 0x80
endfunction

function! s:InspectInt16(idx, little_endian)
  let l:result = s:InspectUint16(a:idx, a:little_endian)
  if l:result == -1 | return -1 | endif

  return xor(l:result, 0x8000) - 0x8000
endfunction

function! s:InspectInt32(idx, little_endian)
  let l:result = s:InspectUint32(a:idx, a:little_endian)
  if l:result == -1 | return -1 | endif

  return xor(l:result, 0x80000000) - 0x80000000
endfunction

function! s:InspectInt64(idx, little_endian)
  let l:result = s:InspectUint64(a:idx, a:little_endian)
  if l:result == -1 | return -1 | endif

  return l:result
endfunction

"------------------------------
" Floating point numbers
"
function! s:InspectFloat32(idx, little_endian)
  if a:idx + 4 > s:memvwr_blob_len | return -1 | endif

  let l:result  = 0
  let l:u32_val = s:InspectUint32(a:idx, a:little_endian)

  let l:sign     = and(0x80000000, l:u32_val)
  let l:exponent = and(0x7F800000, l:u32_val)
  let l:mantissa = and(0x7FFFFF, l:u32_val)

  let s:f32_sign     = (l:sign != 0) ? 1 : 0
  let s:f32_exponent = MemvwrShiftRight(l:exponent, 23)
  let s:f32_mantissa = l:mantissa

  let l:unbiased_exponent = 0
  let l:actual_mantissa   = 1.0

  " Check for reserved values (Infinity, NaN)
  if s:f32_exponent == 255
    if s:f32_mantissa == 0
      let s:f32_type = 'Infinity'
      let l:result = str2float('inf')
    else
      let s:f32_type = 'NaN'
      let l:result = str2float('nan')
    endif

  elseif s:f32_exponent == 0
    if s:f32_mantissa == 0
      let s:f32_type = 'Zero'
      let l:result = 0.0
    else
      let s:f32_type = 'Subnormal'
      let l:unbiased_exponent = -126
      let l:actual_mantissa   = 0.0
    endif

  else
    let s:f32_type = 'Normal'
    let l:unbiased_exponent = s:f32_exponent - 127
    let l:actual_mantissa   = 1.0
  endif

  " Calculate the floating point value for Normal and Subnormal numbers
  if s:f32_type == 'Normal' || s:f32_type == 'Subnormal'
    let l:shift_amt = 0.5
    let l:bit_idx = 22

    while l:bit_idx >= 0
      let l:mask = MemvwrShiftLeft(1, l:bit_idx)
      if and(l:mask, s:f32_mantissa)
        let l:actual_mantissa += l:shift_amt
      endif

      let l:shift_amt = l:shift_amt / 2.0
      let l:bit_idx -= 1
    endwhile

    let l:result = l:actual_mantissa * pow(2.0, l:unbiased_exponent)
  endif

  if s:f32_sign == 1 && s:f32_type != 'NaN'
    let l:result = -l:result
  endif

  return l:result
endfunction

function! s:InspectFloat64(idx, little_endian)
  if a:idx + 8 > s:memvwr_blob_len | return -1 | endif

  let l:result  = 0
  let l:u64_val = s:InspectUint64(a:idx, a:little_endian)

  " NOTE: l:sign -> check for negative signed 64-bit Number type (assumed)
  let l:sign     = (l:u64_val < 0) ? 1 : 0
  let l:exponent = and(0x7FF0000000000000, l:u64_val)
  let l:mantissa = and(0x0FFFFFFFFFFFFF, l:u64_val)

  let s:f64_sign     = l:sign
  let s:f64_exponent = MemvwrShiftRight(l:exponent, 52)
  let s:f64_mantissa = l:mantissa

  let l:unbiased_exponent = 0
  let l:actual_mantissa   = 1.0

  " Check for reserved values (Infinity, NaN)
  if s:f64_exponent == 2047
    if s:f64_mantissa == 0
      let s:f64_type = 'Infinity'
      let l:result = str2float('inf')
    else
      let s:f64_type = 'NaN'
      let l:result = str2float('nan')
    endif

  elseif s:f64_exponent == 0
    if s:f64_mantissa == 0
      let s:f64_type = 'Zero'
      let l:result = 0.0
    else
      let s:f64_type = 'Subnormal'
      let l:unbiased_exponent = -1022
      let l:actual_mantissa   = 0.0
    endif

  else
    let s:f64_type = 'Normal'
    let l:unbiased_exponent = s:f64_exponent - 1023
    let l:actual_mantissa   = 1.0
  endif

  " Calculate the floating point value for Normal and Subnormal numbers
  if s:f64_type == 'Normal' || s:f64_type == 'Subnormal'
    let l:shift_amt = 0.5
    let l:bit_idx = 51

    while l:bit_idx >= 0
      let l:mask = MemvwrShiftLeft(1, l:bit_idx)
      if and(l:mask, s:f64_mantissa)
        let l:actual_mantissa += l:shift_amt
      endif

      let l:shift_amt = l:shift_amt / 2.0
      let l:bit_idx -= 1
    endwhile

    let l:result = l:actual_mantissa * pow(2.0, l:unbiased_exponent)
  endif

  if s:f64_sign == 1 && s:f64_type != 'NaN'
    let l:result = -l:result
  endif

  return l:result
endfunction

"------------------------------
" Debug & State
"
function! s:MemvwrStateStr()
  let l:lines = []

  call extend(l:lines, [
         \   printf("%-*s", 36, 's:memvwr_name:')                       . s:memvwr_name
         \ , printf("%-*s", 36, 's:memvwr_bufnr:')                      . s:memvwr_bufnr
         \ , printf("%-*s", 36, 's:memvwr_winid:')                      . s:memvwr_winid
         \ , printf("%-*s", 36, 's:memvwr_blob:')                       . string(s:memvwr_blob)
         \ , printf("%-*s", 36, 's:memvwr_blob_len:')                   . s:memvwr_blob_len
         \ , printf("%-*s", 36, 's:memvwr_start_addr:')                 . s:memvwr_start_addr
         \ , printf("%-*s", 36, 's:memvwr_bytes_per_row:')              . s:memvwr_bytes_per_row
         \ , printf("%-*s", 36, 's:memvwr_fmt:')                        . s:memvwr_fmt
         \ , printf("%-*s", 36, 's:memvwr_fmt_base:')                   . s:memvwr_fmt_base
         \ , printf("%-*s", 36, 's:memvwr_fmt_width:')                  . s:memvwr_fmt_width
         \ , printf("%-*s", 36, 's:memvwr_addr_style:')                 . s:memvwr_addr_style
         \ , printf("%-*s", 36, 's:memvwr_header_str:')                 . s:memvwr_header_str
         \ , printf("%-*s", 36, 's:memvwr_addr_label_cache:')           . s:memvwr_addr_label_cache
         \ , printf("%-*s", 36, 's:memvwr_column_bytes:')               . s:memvwr_column_bytes
         \ , printf("%-*s", 36, 's:memvwr_column_ascii:')               . s:memvwr_column_ascii
         \ , printf("%-*s", 36, 's:memvwr_format_str_addr:')            . s:memvwr_format_str_addr
         \ , printf("%-*s", 36, 's:memvwr_format_str_bytes:')           . s:memvwr_format_str_bytes
         \ , printf("%-*s", 36, 's:memvwr_cursor_line:')                . s:memvwr_cursor_line
         \ , printf("%-*s", 36, 's:memvwr_cursor_col:')                 . s:memvwr_cursor_col
         \ , printf("%-*s", 36, 's:memvwr_cursor_is_valid:')            . s:memvwr_cursor_is_valid
         \ , printf("%-*s", 36, 's:memvwr_cursor_blob_idx:')            . s:memvwr_cursor_blob_idx
         \ , printf("%-*s", 36, 's:memvwr_cursor_match_col:')           . s:memvwr_cursor_match_col
         \ , printf("%-*s", 36, 's:memvwr_cursor_match_len:')           . s:memvwr_cursor_match_len
         \ , printf("%-*s", 36, 's:memvwr_last_valid_cursor_blob_idx:') . s:memvwr_last_valid_cursor_blob_idx
         \ , printf("%-*s", 36, 's:memvwr_byte_jump:')                  . s:memvwr_byte_jump
         \ , printf("%-*s", 36, 's:memvwr_is_little_endian:')           . s:memvwr_is_little_endian
         \ , printf("%-*s", 36, 's:memvwr_inspector_timer:')            . s:memvwr_inspector_timer
         \ , printf("%-*s", 36, 's:memvwr_info_win_name:')              . s:memvwr_info_win_name
         \ , printf("%-*s", 36, 's:memvwr_info_win_bufnr:')             . s:memvwr_info_win_bufnr
         \ , printf("%-*s", 36, 's:memvwr_info_win_winid:')             . s:memvwr_info_win_winid
         \ , printf("%-*s", 36, 's:memvwr_popup_info_name:')            . s:memvwr_popup_info_name
         \ , printf("%-*s", 36, 's:memvwr_popup_info_bufnr:')           . s:memvwr_popup_info_bufnr
         \ , printf("%-*s", 36, 's:memvwr_popup_info_winid:')           . s:memvwr_popup_info_winid
         \ , printf("%-*s", 36, 's:memvwr_popup_inspector_name:')       . s:memvwr_popup_inspector_name
         \ , printf("%-*s", 36, 's:memvwr_popup_inspector_bufnr:')      . s:memvwr_popup_inspector_bufnr
         \ , printf("%-*s", 36, 's:memvwr_popup_inspector_winid:')      . s:memvwr_popup_inspector_winid
         \ , printf("%-*s", 36, 's:f32_sign:')                          . s:f32_sign
         \ , printf("%-*s", 36, 's:f32_exponent:')                      . s:f32_exponent
         \ , printf("%-*s", 36, 's:f32_mantissa:')                      . s:f32_mantissa
         \ , printf("%-*s", 36, 's:f32_type:')                          . s:f32_type
         \ , printf("%-*s", 36, 's:f64_sign:')                          . s:f64_sign
         \ , printf("%-*s", 36, 's:f64_exponent:')                      . s:f64_exponent
         \ , printf("%-*s", 36, 's:f64_mantissa:')                      . s:f64_mantissa
         \ , printf("%-*s", 36, 's:f64_type:')                          . s:f64_type
         \ , printf("%-*s", 36, 's:memvwr_edited_byte_info:')           . string(s:memvwr_edited_byte_info)
         \ , printf("%-*s", 36, 's:memvwr_edited_byte_prev_val:')       . s:memvwr_edited_byte_prev_val
         \ , printf("%-*s", 36, 's:memvwr_edit_mode_info:')             . string(s:memvwr_edit_mode_info)
         \ , printf("%-*s", 36, 's:memvwr_edit_mode_prev_bufline:')     . s:memvwr_edit_mode_prev_bufline
         \ ])

  return l:lines
endfunction

"------------------------------
" Temp - remove later
"
" NOTE: see `:help type()` and `:help a:000` (only string args)
func! s:Mem(...)
  let l:start_addr    = s:memvwr_start_addr    " flag:'s' idx:0
  let l:bytes_per_row = s:memvwr_bytes_per_row " flag:'n' idx:1
  let l:fmt           = s:memvwr_fmt           " flag:'f' idx:2
  let l:addr_style    = s:memvwr_addr_style    " flag:'a' idx:3
  let l:flags = [0, 1, 2, 3]
  let l:idx   = -1

  for l:arg in a:000
    if l:arg[0] == 's'
      let l:idx = 0
    elseif l:arg[0] == 'n'
      let l:idx = 1
    elseif l:arg[0] == 'f'
      let l:idx = 2
    elseif l:arg[0] == 'a'
      let l:idx = 3
    endif
    if l:idx >= 0 | let l:arg = l:arg[1:] | endif

    let x = str2nr(l:arg, 10)

    if l:idx == 0
      let l:start_addr = x
    elseif l:idx == 1
      let l:bytes_per_row = x
    elseif l:idx == 2
      let l:fmt = l:arg
    elseif l:idx == 3
      let l:addr_style = x
    else
      if x > 0
        let l:bytes_per_row = x
      else
        let l:fmt = l:arg
      endif
    endif
  endfor

  echo printf("%-*s", 18, 'l:start_addr:')    . l:start_addr
  echo printf("%-*s", 18, 'l:bytes_per_row:') . l:bytes_per_row
  echo printf("%-*s", 18, 'l:fmt:')           . l:fmt
  echo printf("%-*s", 18, 'l:addr_style:')    . l:addr_style
  call MemvwrFromBlob(s:memvwr_blob, l:start_addr, l:bytes_per_row, l:fmt, l:addr_style)
endfunc
command! -nargs=* Mem call s:MemvwrOpen() | call s:Mem(<f-args>)

let s:memvwr_test_blob = 0z00000000.80000000.3F800000.BF800000.7F800000.FF800000.7FC00000.00000001.40490FDB.00000000.00000000.80000000.00000000.3FF00000.00000000.BFF00000.00000000.7FF00000.00000000.FFF00000.00000000.7FF80000.00000000.400921FB.54442D18.40000000.00000000.0000007F.FFFFFFFF.FFFFFFFF
let s:memvwr_test_blob_len = len(s:memvwr_test_blob)

command!          MemvwrTest       call s:MemvwrOpen() | call MemvwrFromBlob(s:memvwr_test_blob, 0, 4, 'x', 3) | call s:MemvwrInfoWinOpen()

" Test blob (Big-Endian 32-bit float):
" -----------------------------------------------------------------------
" Offset | Description          | Hex Value  | Sign | Exponent | Mantissa
" -----------------------------------------------------------------------
"  0     | Positive Zero (+0.0) | 0x00000000 | '+'  | 0x00     | 0x000000
"  4     | Negative Zero (-0.0) | 0x80000000 | '-'  | 0x00     | 0x000000
"  8     | Positive One (+1.0)  | 0x3F800000 | '+'  | 0x7F     | 0x000000
" 12     | Negative One (-1.0)  | 0xBF800000 | '-'  | 0x7F     | 0x000000
" 16     | +Infinity            | 0x7F800000 | '+'  | 0xFF     | 0x000000
" 20     | -Infinity            | 0xFF800000 | '-'  | 0xFF     | 0x000000
" 24     | NaN                  | 0x7FC00000 | '+'  | 0xFF     | 0x400000
" 28     | Smallest Subnormal   | 0x00000001 | '+'  | 0x00     | 0x000001
" 32     | Pi Approx (+3.14159) | 0x40490FDB | '+'  | 0x80     | 0x490FDB

" Test blob (Big-Endian 64-bit float):
" --------------------------------------------------------------------------------
" Offset | Description          | Hex Value           | Sign | Exponent | Mantissa
" --------------------------------------------------------------------------------
" 36     | Positive Zero (+0.0) | 0x00000000 00000000 | '+'  | 0x000    | 0x0000000000000
" 44     | Negative Zero (-0.0) | 0x80000000 00000000 | '-'  | 0x000    | 0x0000000000000
" 52     | Positive One (+1.0)  | 0x3FF00000 00000000 | '+'  | 0x3FF    | 0x0000000000000
" 60     | Negative One (-1.0)  | 0xBFF00000 00000000 | '-'  | 0x3FF    | 0x0000000000000
" 68     | +Infinity            | 0x7FF00000 00000000 | '+'  | 0x7FF    | 0x0000000000000
" 76     | -Infinity            | 0xFFF00000 00000000 | '-'  | 0x7FF    | 0x0000000000000
" 84     | NaN                  | 0x7FF80000 00000000 | '+'  | 0x7FF    | 0x8000000000000
" 92     | Pi Approx (+3.14159) | 0x400921FB 54442D18 | '+'  | 0x400    | 0x921FB54442D18


"============================================================
" Editing the blob
"============================================================
function! s:MemvwrToggleLastEditedByte()
  if empty(s:memvwr_edited_byte_info)
    echomsg '[s:MemvwrToggleLastEditedByte] No byte was edited yet. Aborting...'
    return
  endif
  call MemvwrEditByte(s:memvwr_edited_byte_info[0], s:memvwr_edited_byte_prev_val)
  call MemvwrSetCursorToByte(s:memvwr_edited_byte_info[0])
endfunction

function! s:MemvwrEditByteModeEnter()
  let s:memvwr_edit_mode_info = MemvwrGetByteInfo(s:memvwr_last_valid_cursor_blob_idx)
  if empty(s:memvwr_edit_mode_info)
    echomsg '[s:MemvwrEditByteModeEnter] Empty byte info from idx=' . s:memvwr_last_valid_cursor_blob_idx . '. Aborting...'
    return
  endif
  let s:memvwr_edit_mode_prev_bufline = getbufoneline(s:memvwr_bufnr, s:memvwr_edit_mode_info[1])

  call cursor(s:memvwr_edit_mode_info[1], s:memvwr_edit_mode_info[2])
  call s:MemvwrUIUpdate()
  call matchaddpos('IncSearch', [[s:memvwr_cursor_line, s:memvwr_cursor_col, s:memvwr_fmt_width]])

  let s:save_showmode = &showmode
  let &showmode = 0
  silent! execute 'startreplace'
  echohl ModeMsg | echo '-- EDIT BYTE --' | echohl None

  augroup MemvwrEditingMode
    autocmd!
    autocmd InsertLeave,WinLeave <buffer> ++once call s:MemvwrEditByteModeLeave()
    autocmd InsertCharPre        <buffer> call s:MemvwrEditByteModeCharPre()
    autocmd CursorMovedI         <buffer> call s:MemvwrEditByteModeMovedI()
    inoremap            <silent> <buffer> <CR> <Esc>
    inoremap            <silent> <buffer> <Del> <Nop>
  augroup END
endfunction

function! s:MemvwrEditByteModeLeave()
  call cursor(s:memvwr_edit_mode_info[1], s:memvwr_edit_mode_info[2])
  let l:byte_str = expand('<cword>')
  let l:new_val = MemvwrStr2Nr(l:byte_str, s:memvwr_fmt_base)

  let l:result = MemvwrEditByte(s:memvwr_edit_mode_info[0], l:new_val)
  if l:result != 0 && l:result != 3
    " Rewrite the line to it's original form
    call setbufline(s:memvwr_bufnr, s:memvwr_edit_mode_info[1], s:memvwr_edit_mode_prev_bufline)
    echohl WarningMsg | echo 'Error ' . l:result . ' while trying to edit byte at idx=' . s:memvwr_edit_mode_info[0] | echohl None
  endif

  let &showmode = s:save_showmode
  if l:result == 0 || l:result == 3 | echo '' | endif
  silent! autocmd! MemvwrEditingMode
  silent! iunmap <buffer> <CR>
  silent! iunmap <buffer> <Del>
  silent! execute 'stopinsert'
  if l:result != 0
    call s:MemvwrUIUpdate()
  endif
endfunction

" NOTE: see `:help InsertCharPre`
function! s:MemvwrEditByteModeCharPre()
  if stridx(s:VALID_CHARS[s:memvwr_fmt_base], v:char) == -1
    let v:char = ''
  else
    let v:char = tolower(v:char)
  endif
endfunction

" Keep the cursor bound to the byte being edited
" NOTE: see `:help CursorMovedI`
function! s:MemvwrEditByteModeMovedI()
  let l:cursor_line = line('.')
  let l:cursor_col  = col('.')
  if   l:cursor_line != s:memvwr_edit_mode_info[1]
  \ || l:cursor_col > (s:memvwr_edit_mode_info[2] + s:memvwr_fmt_width - 1)
  \ || l:cursor_col < (s:memvwr_edit_mode_info[2])

    call cursor(s:memvwr_edit_mode_info[1], s:memvwr_edit_mode_info[2])
  endif
endfunction

" Return 0 if a byte edit atempt is valid, non-zero otherwise.
function! s:MemvwrCheckByteEdit(byte_info, prev_val, new_val)
  let l:result = 0

  if empty(a:byte_info)
    echomsg '[s:MemvwrCheckByteEdit] Editing byte info is empty. Probably caused by an invalid blob index.'
    let l:result = 1

  elseif a:new_val < 0 || a:new_val > 255
    echomsg '[s:MemvwrCheckByteEdit] Invalid new value (' . a:new_val . ').'
    let l:result = 2

  elseif a:new_val == a:prev_val
    if s:debug != 0
      echomsg '[s:MemvwrCheckByteEdit] New value and previous value are the same (' . a:new_val . ').'
    endif
    let l:result = 3
  endif

  return l:result
endfunction

" Update the blob value, and the byte/ASCII representation in the buffer.
" NOTE: should be called after a `s:MemvwrCheckByteEdit()`.
function! s:MemvwrCommitByteEdit(byte_info, new_val)
  " info list = [blob idx, line, bytes col, ascii col]
  " columns start at col 1, so -1 for using them as string indexes:
  let l:blob_idx  = a:byte_info[0]
  let l:line      = a:byte_info[1]
  let l:bytes_col = a:byte_info[2] - 1
  let l:ascii_col = a:byte_info[3] - 1
  let l:byte_bufline = getbufoneline(s:memvwr_bufnr, l:line)

  let s:memvwr_blob[l:blob_idx] = a:new_val

  " Reconstruct the buffer line with the edited byte
  let l:byte_str   = printf(s:memvwr_format_str_bytes, a:new_val)
  let l:ascii_char = (a:new_val >= 33 && a:new_val <= 126) ? nr2char(a:new_val) : '.'

  " Edit the line string replacing the old value and ASCII byte representation with the new one
  let l:new_byte_line_str  = slice(l:byte_bufline, 0, l:bytes_col)
  let l:new_byte_line_str .= l:byte_str . ' '
  let l:new_byte_line_str .= slice(l:byte_bufline, l:bytes_col + s:memvwr_fmt_width + 1, l:ascii_col)
  let l:new_byte_line_str .= l:ascii_char
  let l:new_byte_line_str .= slice(l:byte_bufline, l:ascii_col + 1)

  call setbufline(s:memvwr_bufnr, l:line, l:new_byte_line_str)
endfunction


"============================================================
" Global interface & Bit-shift ops
"============================================================
function! MemvwrFromBlob(blob, start_addr, bytes_per_row=16, fmt='x', addr_style=0)
  let l:blob_len = len(a:blob)
  if l:blob_len < 1 || type(a:blob) != v:t_blob
    echomsg '[MemvwrFromBlob] Invalid blob argument. Aborting...'
    return
  endif

  if !bufexists(s:memvwr_bufnr)
    call s:MemvwrOpen()
  endif

  " Save (and normalize) arguments
  let s:memvwr_blob          = a:blob
  let s:memvwr_blob_len      = l:blob_len
  let s:memvwr_start_addr    = a:start_addr
  let s:memvwr_bytes_per_row = (a:bytes_per_row > 0) ? a:bytes_per_row : 1
  let s:memvwr_fmt           = a:fmt
  let s:memvwr_addr_style    = a:addr_style
  let s:memvwr_edited_byte_info = []
  let s:memvwr_last_valid_cursor_blob_idx = 0

  " Update timestamp, format and header strings, and the bytes and ASCII fields start column
  let s:memvwr_timestamp = strftime("%T")
  call s:MemvwrUpdateLayout()

  "------------------------------
  " Generate rows iterating over blob
  " (byte index = i + j).
  "
  let l:mem_lines = []
  let i = 0
  while i < s:memvwr_blob_len
    let l:bytes_str = ''
    let l:ascii_str = ''

    let j = 0
    while j < s:memvwr_bytes_per_row
      if (j + i) < s:memvwr_blob_len
        let l:byte_val   = s:memvwr_blob[i+j]
        let l:bytes_str .= printf(' ' . s:memvwr_format_str_bytes, l:byte_val)

        if l:byte_val >= 33 && l:byte_val <= 126
          let l:ascii_str .= nr2char(l:byte_val)
        else
          let l:ascii_str .= '.'
        endif
      else
        " Pad with spaces
        let l:bytes_str .= printf(" %*s", s:memvwr_fmt_width, ' ')
        let l:ascii_str .= ' '
      endif
      let j += 1
    endwhile

    " Append row to lines list: [address:][ bytes]  [ASCII]
    call add(l:mem_lines, printf(s:memvwr_format_str_addr . "%s  %s", s:memvwr_start_addr+i, l:bytes_str, l:ascii_str))
    let i += j
  endwhile

  " Add info line at the end
  call add(l:mem_lines, printf("End of memory dump. [%s | START:0x%x | BYTES:%d]",
                             \ s:memvwr_timestamp, s:memvwr_start_addr, s:memvwr_blob_len))

  " Clear entire buffer and write l:mem_lines to it
  silent call deletebufline(s:memvwr_bufnr, 1, '$')
  call setbufline(s:memvwr_bufnr, 1, l:mem_lines)
endfunction

function! MemvwrFromFile(fname, start_addr=0, bytes_per_row=16, fmt='x', addr_style=0)
  let l:blob = readblob(a:fname)
  if empty(l:blob)
    echomsg '[MemvwrFromFile] Empty blob from readblob("' . a:fname . '"). Aborting...'
    return
  endif
  call MemvwrFromBlob(l:blob, a:start_addr, a:bytes_per_row, a:fmt, a:addr_style)
endfunction

function! MemvwrWriteToFile(fname='')
  let l:fname = a:fname

  if empty(l:fname)
    let l:user_folder = fnamemodify('~', ':p')
    " Prompt for a file name (input() doesn't add a '\n')
    let l:fname = input('Write binary blob to: ', l:user_folder . 'memvwr_blob', 'file')
    echo "\n"
  endif
  " input() returns an empty string for <Esc>
  if empty(l:fname)
    echomsg '[MemvwrWriteToFile] Aborted...'
    return
  endif

  call writefile(s:memvwr_blob, l:fname, 'bs')
endfunction

" Return non-zero on fail or invalid arguments.
" If notify == 1, store info about the edited byte, to be used by s:MemvwrToggleLastEditedByte().
" If notify != 1, don't store or overwrite previous edit info, while also skipping callback call.
" NOTE: the callback function is meant to be used with things like GDB's set command,
"       for now, to poke a byte in the debuggee: g:Memvwr_edit_byte_cb(ABS_ADDR, NEW_VAL).
function! MemvwrEditByte(idx, new_val, notify=1)
  let l:result = 0
  let l:byte_info = MemvwrGetByteInfo(a:idx)

  if empty(l:byte_info)
    echomsg '[MemvwrEditByte] Invalid byte index argument (a:idx=' . a:idx . '). Aborting...'
    let l:result = -1

  else
    " info list = [blob idx, line, bytes col, ascii col]
    let l:new_val  = type(a:new_val) == v:t_string ? MemvwrStr2Nr(a:new_val) : a:new_val
    let l:prev_val = s:memvwr_blob[l:byte_info[0]]

    let l:result = s:MemvwrCheckByteEdit(l:byte_info, l:prev_val, l:new_val)
    if l:result == 0
      call s:MemvwrCommitByteEdit(l:byte_info, l:new_val)
      call s:MemvwrUIUpdate()

      if a:notify == 1
        let s:memvwr_edited_byte_info = l:byte_info
        let s:memvwr_edited_byte_prev_val = l:prev_val
        " Pass byte edit context information to callback
        if exists('g:Memvwr_edit_byte_cb') && type(g:Memvwr_edit_byte_cb) == v:t_func
          call g:Memvwr_edit_byte_cb(#{
                \   idx: l:byte_info[0]
                \ , abs_addr: s:memvwr_start_addr + l:byte_info[0]
                \ , prev_val: l:prev_val
                \ , new_val: l:new_val
                \ })
        endif
      elseif !empty(s:memvwr_edited_byte_info) && l:byte_info[0] == s:memvwr_edited_byte_info[0]
        let s:memvwr_edited_byte_info = []
      endif
    endif
  endif

  return l:result
endfunction

" Return a dictionary containing all state and config variables, similar
" to `getwininfo()`, or return them individually.
" NOTE: The returned dictionary is a new allocation, but s:memvwr_blob and
"       s:memvwr_edited_byte_info are passed by reference in both cases.
"       See `:help blob-modification` and `:help list-modification`
function! MemvwrGetInfo(key='all')
  let l:result = {}

  if a:key != 'all'
    if a:key == 'name'
      let l:result = s:memvwr_name
    elseif a:key == 'bufnr'
      let l:result = s:memvwr_bufnr
    elseif a:key == 'winid'
      let l:result = s:memvwr_winid
    elseif a:key == 'blob'
      let l:result = s:memvwr_blob
    elseif a:key == 'blob_len'
      let l:result = s:memvwr_blob_len
    elseif a:key == 'start_addr'
      let l:result = s:memvwr_start_addr
    elseif a:key == 'bytes_per_row'
      let l:result = s:memvwr_bytes_per_row
    elseif a:key == 'fmt'
      let l:result = s:memvwr_fmt
    elseif a:key == 'fmt_base'
      let l:result = s:memvwr_fmt_base
    elseif a:key == 'fmt_width'
      let l:result = s:memvwr_fmt_width
    elseif a:key == 'timestamp'
      let l:result = s:memvwr_timestamp
    elseif a:key == 'addr_style'
      let l:result = s:memvwr_addr_style
    elseif a:key == 'addr_label_cache'
      let l:result = s:memvwr_addr_label_cache
    elseif a:key == 'header_str'
      let l:result = s:memvwr_header_str
    elseif a:key == 'column_bytes'
      let l:result = s:memvwr_column_bytes
    elseif a:key == 'column_ascii'
      let l:result = s:memvwr_column_ascii
    elseif a:key == 'format_str_addr'
      let l:result = s:memvwr_format_str_addr
    elseif a:key == 'format_str_bytes'
      let l:result = s:memvwr_format_str_bytes
    elseif a:key == 'cursor_line'
      let l:result = s:memvwr_cursor_line
    elseif a:key == 'cursor_col'
      let l:result = s:memvwr_cursor_col
    elseif a:key == 'cursor_is_valid'
      let l:result = s:memvwr_cursor_is_valid
    elseif a:key == 'cursor_blob_idx'
      let l:result = s:memvwr_cursor_blob_idx
    elseif a:key == 'cursor_match_col'
      let l:result = s:memvwr_cursor_match_col
    elseif a:key == 'cursor_match_len'
      let l:result = s:memvwr_cursor_match_len
    elseif a:key == 'last_valid_cursor_blob_idx'
      let l:result = s:memvwr_last_valid_cursor_blob_idx
    elseif a:key == 'byte_jump'
      let l:result = s:memvwr_byte_jump
    elseif a:key == 'is_little_endian'
      let l:result = s:memvwr_is_little_endian
    elseif a:key == 'inspector_timer'
      let l:result = s:memvwr_inspector_timer
    elseif a:key == 'info_win_name'
      let l:result = s:memvwr_info_win_name
    elseif a:key == 'info_win_bufnr'
      let l:result = s:memvwr_info_win_bufnr
    elseif a:key == 'info_win_winid'
      let l:result = s:memvwr_info_win_winid
    elseif a:key == 'popup_info_name'
      let l:result = s:memvwr_popup_info_name
    elseif a:key == 'popup_info_bufnr'
      let l:result = s:memvwr_popup_info_bufnr
    elseif a:key == 'popup_info_winid'
      let l:result = s:memvwr_popup_info_winid
    elseif a:key == 'popup_inspector_name'
      let l:result = s:memvwr_popup_inspector_name
    elseif a:key == 'popup_inspector_bufnr'
      let l:result = s:memvwr_popup_inspector_bufnr
    elseif a:key == 'popup_inspector_winid'
      let l:result = s:memvwr_popup_inspector_winid
    elseif a:key == 'f32_sign'
      let l:result = s:f32_sign
    elseif a:key == 'f32_exponent'
      let l:result = s:f32_exponent
    elseif a:key == 'f32_mantissa'
      let l:result = s:f32_mantissa
    elseif a:key == 'f32_type'
      let l:result = s:f32_type
    elseif a:key == 'f64_sign'
      let l:result = s:f64_sign
    elseif a:key == 'f64_exponent'
      let l:result = s:f64_exponent
    elseif a:key == 'f64_mantissa'
      let l:result = s:f64_mantissa
    elseif a:key == 'f64_type'
      let l:result = s:f64_type
    elseif a:key == 'edited_byte_info'
      let l:result = s:memvwr_edited_byte_info
    elseif a:key == 'edited_byte_prev_val'
      let l:result = s:memvwr_edited_byte_prev_val
    elseif a:key == 'edit_mode_info'
      let l:result = s:memvwr_edit_mode_info
    elseif a:key == 'edit_mode_prev_bufline'
      let l:result = s:memvwr_edit_mode_prev_bufline
    else
      echomsg '[MemvwrGetInfo] Invalid key argument "' . a:key . '".'
    endif

  else
    let l:result = {
          \   'name': s:memvwr_name
          \ , 'bufnr': s:memvwr_bufnr
          \ , 'winid': s:memvwr_winid
          \ , 'blob': s:memvwr_blob
          \ , 'blob_len': s:memvwr_blob_len
          \ , 'start_addr': s:memvwr_start_addr
          \ , 'bytes_per_row': s:memvwr_bytes_per_row
          \ , 'fmt': s:memvwr_fmt
          \ , 'fmt_base': s:memvwr_fmt_base
          \ , 'fmt_width': s:memvwr_fmt_width
          \ , 'timestamp': s:memvwr_timestamp
          \ , 'addr_style': s:memvwr_addr_style
          \ , 'addr_label_cache': s:memvwr_addr_label_cache
          \ , 'header_str': s:memvwr_header_str
          \ , 'column_bytes': s:memvwr_column_bytes
          \ , 'column_ascii': s:memvwr_column_ascii
          \ , 'format_str_addr': s:memvwr_format_str_addr
          \ , 'format_str_bytes': s:memvwr_format_str_bytes
          \ , 'cursor_line': s:memvwr_cursor_line
          \ , 'cursor_col': s:memvwr_cursor_col
          \ , 'cursor_is_valid': s:memvwr_cursor_is_valid
          \ , 'cursor_blob_idx': s:memvwr_cursor_blob_idx
          \ , 'cursor_match_col': s:memvwr_cursor_match_col
          \ , 'cursor_match_len': s:memvwr_cursor_match_len
          \ , 'last_valid_cursor_blob_idx': s:memvwr_last_valid_cursor_blob_idx
          \ , 'byte_jump': s:memvwr_byte_jump
          \ , 'is_little_endian': s:memvwr_is_little_endian
          \ , 'inspector_timer': s:memvwr_inspector_timer
          \ , 'info_win_name': s:memvwr_info_win_name
          \ , 'info_win_bufnr': s:memvwr_info_win_bufnr
          \ , 'info_win_winid': s:memvwr_info_win_winid
          \ , 'popup_info_name': s:memvwr_popup_info_name
          \ , 'popup_info_bufnr': s:memvwr_popup_info_bufnr
          \ , 'popup_info_winid': s:memvwr_popup_info_winid
          \ , 'popup_inspector_name': s:memvwr_popup_inspector_name
          \ , 'popup_inspector_bufnr': s:memvwr_popup_inspector_bufnr
          \ , 'popup_inspector_winid': s:memvwr_popup_inspector_winid
          \ , 'f32_sign': s:f32_sign
          \ , 'f32_exponent': s:f32_exponent
          \ , 'f32_mantissa': s:f32_mantissa
          \ , 'f32_type': s:f32_type
          \ , 'f64_sign': s:f64_sign
          \ , 'f64_exponent': s:f64_exponent
          \ , 'f64_mantissa': s:f64_mantissa
          \ , 'f64_type': s:f64_type
          \ , 'edited_byte_info': s:memvwr_edited_byte_info
          \ , 'edited_byte_prev_val': s:memvwr_edited_byte_prev_val
          \ , 'edit_mode_info': s:memvwr_edit_mode_info
          \ , 'edit_mode_prev_bufline': s:memvwr_edit_mode_prev_bufline
          \ }
  endif

  return l:result
endfunction

" Return a byte blob index and it's coordinates in a list [blob idx, line, bytes col, ascii col]
" Modes: 
"   Absolute | byte at blob index N (0 is the first byte)
"   Relative | offset N bytes from current or last valid byte under cursor (supports negative N)
"   Row Byte | row byte N of the cursor line (0 to bytes_per_row - 1)
" NOTE: the input idx can have a '+' or '-' prefix for Relative mode, and '|' prefix for Row Byte mode.
function! MemvwrGetByteInfo(idx)
  let l:result = []
  let l:blob_idx = (type(a:idx) == v:t_number)
                 \ ? a:idx
                 \ : s:MemvwrResolveAbsBlobIdx(a:idx)

  if l:blob_idx >= 0 && l:blob_idx < s:memvwr_blob_len
    let l:line = l:blob_idx / s:memvwr_bytes_per_row + 1
    let l:row_byte_number = l:blob_idx % s:memvwr_bytes_per_row

    let l:bytes_col = s:memvwr_column_bytes + l:row_byte_number * (s:memvwr_fmt_width + 1)
    let l:ascii_col = s:memvwr_column_ascii + l:row_byte_number
    let l:result = [l:blob_idx, l:line, l:bytes_col, l:ascii_col]
  endif

  return l:result
endfunction

function! MemvwrSetCursorToByte(idx)
  if bufnr('%') != s:memvwr_bufnr
    let l:target_winid = s:MemvwrTargetWinid()
    if l:target_winid <= 0 || !win_gotoid(l:target_winid) | return | endif
  endif

  let l:byte_info = MemvwrGetByteInfo(a:idx)
  if !empty(l:byte_info)
    call cursor(l:byte_info[1], l:byte_info[2])
  else
    echomsg '[MemvwrSetCursorToByte] Empty list returned from MemvwrGetByteInfo(' . a:idx . ')'
  endif
endfunction

" Restore the cursor elements to the last valid byte index and force an UI update.
function! MemvwrRestoreLastValidCursor(goto_winid=0)
  call MemvwrSetCursorToByte(s:memvwr_last_valid_cursor_blob_idx)
  call s:MemvwrUIUpdate()
  if a:goto_winid != 0 && a:goto_winid != win_getid()
    call win_gotoid(a:goto_winid)
  endif
endfunction

function! MemvwrStr2Nr(number_str, base=0)
  let l:base = a:base
  if l:base == 0
    let l:base = 10
    if strlen(a:number_str) > 1 && a:number_str[0] == '0'
      let l:ch = a:number_str[1]
      let l:base = (l:ch ==? 'x') ? 16
               \ : (l:ch ==? 'b') ? 2
               \ :                  8
    endif
  endif
  return str2nr(a:number_str, l:base)
endfunction

function! MemvwrShiftLeft(lhs, rhs)
  " NOTE: can't use bit shifts on Neovim. Using 256 multiplier instead.
  if has('nvim')
    let l:result    = a:lhs
    let l:shift_amt = a:rhs

    while l:shift_amt >= 8
      let l:result    *= 256
      let l:shift_amt -= 8
    endwhile

    while l:shift_amt > 0
      let l:result    *= 2
      let l:shift_amt -= 1
    endwhile

    return l:result
  else
    return a:lhs << a:rhs
  endif
endfunction

function! MemvwrShiftRight(lhs, rhs)
  if has('nvim')
    let l:result    = a:lhs
    let l:shift_amt = a:rhs

    while l:shift_amt >= 8
      let l:result    /= 256
      let l:shift_amt -= 8
    endwhile

    while l:shift_amt > 0
      let l:result    /= 2
      let l:shift_amt -= 1
    endwhile

    return l:result
  else
    return a:lhs >> a:rhs
  endif
endfunction

" Return 64-bit integer from any 8-byte blob (assuming Vim's 64-bit signed Number type)
" NOTE: useful when resolving memory addresses from GDB dumps
function! MemvwrParseUint64(blob, little_endian)
  if len(a:blob) != 8 | return -1 | endif

  let l:result = 0
  let l:word0  = 0
  let l:word1  = 0

  " Separate into two 32-bit words
  if a:little_endian
    let l:word0 = or(a:blob[0], MemvwrShiftLeft(a:blob[1], 8))
    let l:word0 = or(l:word0, MemvwrShiftLeft(a:blob[2], 16))
    let l:word0 = or(l:word0, MemvwrShiftLeft(a:blob[3], 24))

    let l:word1 = or(a:blob[4], MemvwrShiftLeft(a:blob[5], 8))
    let l:word1 = or(l:word1, MemvwrShiftLeft(a:blob[6], 16))
    let l:word1 = or(l:word1, MemvwrShiftLeft(a:blob[7], 24))

    let l:result = or(MemvwrShiftLeft(l:word1, 32), l:word0)
  else
    let l:word0 = or(MemvwrShiftLeft(a:blob[0], 24), MemvwrShiftLeft(a:blob[1], 16))
    let l:word0 = or(l:word0, MemvwrShiftLeft(a:blob[2], 8))
    let l:word0 = or(l:word0, a:blob[3])

    let l:word1 = or(MemvwrShiftLeft(a:blob[4], 24), MemvwrShiftLeft(a:blob[5], 16))
    let l:word1 = or(l:word1, MemvwrShiftLeft(a:blob[6], 8))
    let l:word1 = or(l:word1, a:blob[7])

    let l:result = or(MemvwrShiftLeft(l:word0, 32), l:word1)
  endif

  return l:result
endfunction


"------------------------------
" Commands and maps
"
function! s:MemvwrRe(cmd_str, arg='')
  let l:curr_winid = win_getid()
  call s:MemvwrOpen()

  if a:cmd_str == 'reset'
    call MemvwrFromBlob(s:memvwr_blob, s:memvwr_start_addr)
  elseif a:cmd_str == 'regen'
    call MemvwrFromBlob(s:memvwr_blob, s:memvwr_start_addr, s:memvwr_bytes_per_row, s:memvwr_fmt, s:memvwr_addr_style)
  elseif a:cmd_str == 'blob'
    call MemvwrFromBlob(a:arg, s:memvwr_start_addr, s:memvwr_bytes_per_row, s:memvwr_fmt, s:memvwr_addr_style)
  elseif a:cmd_str == 'start_addr'
    call MemvwrFromBlob(s:memvwr_blob, a:arg, s:memvwr_bytes_per_row, s:memvwr_fmt, s:memvwr_addr_style)
  elseif a:cmd_str == 'bytes_per_row'
    call MemvwrFromBlob(s:memvwr_blob, s:memvwr_start_addr, a:arg, s:memvwr_fmt, s:memvwr_addr_style)
  elseif a:cmd_str == 'fmt'
    call MemvwrFromBlob(s:memvwr_blob, s:memvwr_start_addr, s:memvwr_bytes_per_row, a:arg, s:memvwr_addr_style)
  elseif a:cmd_str == 'addr_style'
    call MemvwrFromBlob(s:memvwr_blob, s:memvwr_start_addr, s:memvwr_bytes_per_row, s:memvwr_fmt, a:arg)
  else
    echomsg '[s:MemvwrRe] Invalid command "' . a:cmd_str . '"'
    return
  endif

  call MemvwrRestoreLastValidCursor(l:curr_winid)
endfunction

command! -nargs=? Memvwr        call s:MemvwrOpen(<q-args>)
command!          MemvwrReset   call s:MemvwrRe('reset')
command!          MemvwrRegen   call s:MemvwrRe('regen')
command! -nargs=1 MemvwrReblob  call s:MemvwrRe('blob', <args>)
command! -nargs=1 MemvwrReaddr  call s:MemvwrRe('start_addr', <args>)
command! -nargs=1 MemvwrRebpr   call s:MemvwrRe('bytes_per_row', <args>)
command! -nargs=1 MemvwrRefmt   call s:MemvwrRe('fmt', <q-args>)
command! -nargs=1 MemvwrRestyle call s:MemvwrRe('addr_style', <args>)
command!          MemvwrDI      call s:MemvwrInfoWinOpen()

command! -nargs=1 -complete=file MemvwrFopen  call s:MemvwrOpen() | call MemvwrFromFile(<q-args>, 0, s:memvwr_bytes_per_row, s:memvwr_fmt, s:memvwr_addr_style)
command! -nargs=? -complete=file MemvwrFwrite call MemvwrWriteToFile(<q-args>)

command! -nargs=+ MemvwrEditByte       call MemvwrEditByte(<f-args>)
command!          MemvwrToggleLastEdit call s:MemvwrToggleLastEditedByte()
command! -nargs=1 MemvwrByteJump       call MemvwrSetCursorToByte(<q-args>)

command! MemvwrPopinfo            call s:MemvwrPopupOpenInfo()
command! MemvwrPopinspectorToggle call s:MemvwrPopupInspectorToggle()
command! MemvwrSwapEndianness     let s:memvwr_is_little_endian = (s:memvwr_is_little_endian) ? 0 : 1 | call s:MemvwrUIUpdate()

augroup MemvwrAUG
  autocmd!
  autocmd FileType memvwr autocmd CursorMoved <buffer> call s:MemvwrUIUpdate()
  autocmd FileType memvwr nnoremap   <silent> <buffer> % <Cmd>call <SID>MemvwrSetCursorToMatch()<CR>
  autocmd FileType memvwr nnoremap   <silent> <buffer> I <Cmd>MemvwrPopinfo<CR>
  autocmd FileType memvwr nnoremap   <silent> <buffer> i <Cmd>MemvwrPopinspectorToggle<CR>
  autocmd FileType memvwr nnoremap   <silent> <buffer> J <Cmd>call <SID>MemvwrByteJumpToggle()<CR>
  autocmd FileType memvwr nnoremap   <silent> <buffer> K <Cmd>MemvwrDI<CR>
  autocmd FileType memvwr nnoremap   <silent> <buffer> r <Cmd>call <SID>MemvwrEditByteModeEnter()<CR>
  autocmd FileType memvwr nnoremap   <silent> <buffer> S <Cmd>MemvwrSwapEndianness<CR>
  autocmd FileType memvwr nnoremap   <silent> <buffer> u <Cmd>MemvwrToggleLastEdit<CR>
augroup END
