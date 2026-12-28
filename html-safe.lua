-- html-safe.lua — filtro do pandoc: do texto de um AUTOR (enunciado, nota de exemplo, resolução, notícia, documento da prova) só sai HTML de uma
-- LISTA do que é permitido, e nenhuma referência a coisa de fora é aberta pelo servidor sem passar por aqui (28/12/2026).
--
--   MOJ_HTML_IMG=embed pandoc --sandbox … --lua-filter=html-safe.lua
--
-- SEMPRE com `--sandbox` (as inclusões do org e do LaTeX não leem arquivo) e SEM `--embed-resources` (lá é o pandoc quem abre o arquivo ou a rede,
-- de qualquer atributo que ele conheça). O último filtro da linha: o que outro filtro gerou (graphviz.lua) passa pela mesma lista.
--
-- MOJ_HTML_IMG, o que vale como imagem:
--   embed  (padrão) a figura sai EMBUTIDA (data:) ou não sai: `data:` fica; nome que esteja no MOJ_HTML_IMGLIST (caminhos relativos ao
--          MOJ_HTML_IMGDIR, um por linha — quem chama lista só arquivo regular com extensão de imagem) entra em base64; http(s) é baixada pelo
--          fetch-image.py, que só fala com endereço público. A que não deu vira o nome dela entre colchetes, ou um link se era da rede.
--   link   a página que o navegador abre (notícias): data:, http(s) e caminho do próprio site ficam como estão; nada é lido.
--   only   como o embed, mas SÓ olha as imagens (o HTML já pronto que vira ODT: lá os atributos são instruções dos outros filtros).
--
-- Etiqueta que não está na lista vira TEXTO: o autor a vê na prévia (e um `<nome>` escrito na frase, que o navegador escondia, aparece).
-- Teste: test-html-safe.sh (make test-html-safe).
local MODE = os.getenv('MOJ_HTML_IMG') or 'embed'
local DIR, LIST = os.getenv('MOJ_HTML_IMGDIR') or '', os.getenv('MOJ_HTML_IMGLIST') or ''
local SELF = PANDOC_SCRIPT_FILE:match('^(.*)/[^/]*$') or '.'

local READY = os.getenv('MOJ_HTML_READY') == '1'   -- página pronta (safe_html_ready): a etiqueta fora da lista some e o conteúdo dela fica

local function set(s) local t = {}; for w in s:gmatch('%S+') do t[w] = true end; return t end
local TAGS = set[[p br hr b i u s em strong small big sub sup code pre kbd samp var tt span div center font blockquote a img figure figcaption
  table thead tbody tfoot tr td th caption colgroup col ul ol li dl dt dd h1 h2 h3 h4 h5 h6 details summary abbr cite q mark ins del strike wbr section
  svg g title desc defs polygon polyline path ellipse circle rect line text tspan lineargradient radialgradient stop
  math semantics annotation mrow mi mn mo mtext mspace ms msup msub msubsup mfrac msqrt mroot mover munder munderover mtable mtr mtd mstyle mpadded
  mphantom menclose]]
local ATTRS = set[[id class title lang dir style width height align valign colspan rowspan scope start type reversed value border cellpadding
  cellspacing bgcolor color size face open role aria-label aria-hidden startfrom alt
  viewbox xmlns xmlns:xlink xml:space preserveaspectratio transform fill fill-opacity stroke stroke-width stroke-opacity stroke-dasharray
  stroke-linecap stroke-linejoin points d x y x1 y1 x2 y2 cx cy r rx ry fx fy dx dy text-anchor font-family font-size font-weight font-style
  text-decoration baseline-shift opacity offset stop-color stop-opacity gradientunits gradienttransform
  display encoding mathvariant stretchy form fence separator accent accentunder lspace rspace minsize maxsize movablelimits largeop symmetric
  linethickness columnalign rowalign columnspacing rowspacing columnlines rowlines columnspan displaystyle scriptlevel notation
  tabindex data-sample data-kind]]
local STYLES = set[[text-align text-indent text-decoration text-transform vertical-align white-space word-break overflow-wrap line-height
  letter-spacing color background background-color opacity font font-family font-size font-style font-weight font-variant width height
  min-width max-width min-height max-height margin margin-top margin-right margin-bottom margin-left padding padding-top padding-right
  padding-bottom padding-left border border-top border-right border-bottom border-left border-color border-style border-width border-radius
  border-collapse border-spacing display float clear overflow overflow-x list-style list-style-type table-layout caption-side
  page-break-before page-break-after page-break-inside break-before break-after break-inside columns column-count column-gap gap
  flex flex-wrap flex-direction justify-content align-items stop-color stop-opacity fill stroke]]
local FUNCS = set('rgb rgba hsl hsla calc')
local EXTS = {png = 'image/png', jpg = 'image/jpeg', jpeg = 'image/jpeg', gif = 'image/gif', webp = 'image/webp', svg = 'image/svg+xml'}

local function escq(s) return (s:gsub('[&<>"]', {['&'] = '&amp;', ['<'] = '&lt;', ['>'] = '&gt;', ['"'] = '&quot;'})) end
-- texto que já era HTML: a entidade fica, o resto é escapado
local function esct(s)
  return (s:gsub('&(#?%w*;?)', function(e) return e:match('^#?%w+;$') and '&' .. e or '&amp;' .. e end):gsub('<', '&lt;'):gsub('>', '&gt;'))
end
-- valor de atributo escrito em HTML: só as cinco entidades comuns; outra (que o navegador leria como letra) = nil
local function unesc(v)
  local bad
  v = v:gsub('&(#?%w+;?)', function(e)
    local c = ({['amp;'] = '&', ['lt;'] = '<', ['gt;'] = '>', ['quot;'] = '"', ['#39;'] = "'"})[e]
    if not c and (e:sub(-1) == ';' or e:sub(1, 1) == '#') then bad = true end
    return c
  end)
  return not bad and v or nil
end

-- esquema do endereço como o navegador o lê (ele ignora controle e espaço); '' = relativo
local function scheme(u) return (u:gsub('[%c%s]', ''):match('^([%a][%w+.-]*):') or ''):lower() end
local LINKS = set('http https mailto tel')
local function link_ok(u) local s = scheme(u); return s == '' and not u:find('^[%c%s]*:') or LINKS[s] or false end

local function style(v)
  if v:find('[\\<>@{}]') or v:find('/%*') then return nil end
  local keep, all = {}, true
  for decl in (v .. ';'):gmatch('([^;]*);') do
    if decl:find('%S') then
      local p, x = decl:match('^%s*([%a-]+)%s*:%s*(.-)%s*$')
      local ok = p and STYLES[p:lower()]
      if ok then for f in x:gmatch('([%w-]*)%s*%(') do if f ~= '' and not FUNCS[f:lower()] then ok = false end end end
      if ok then keep[#keep + 1] = p .. ': ' .. x else all = false end
    end
  end
  if all then return v end
  return #keep > 0 and table.concat(keep, '; ') or nil
end
-- atributo permitido -> valor; nil = sai
local function attr(k, v)
  local n = k:lower()
  if n == 'style' then return style(v) end
  if not ATTRS[n] then return nil end
  if v:lower():find('url%s*%(') and not v:find('^url%(#[%w_.-]+%)$') then return nil end   -- degradê do próprio SVG
  return v
end

local files
local function listed(p)
  if not files then
    files = {}
    local f = LIST ~= '' and io.open(LIST)
    if f then for l in f:lines() do files[l] = true end; f:close() end
  end
  return files[p]
end
-- o arquivo é lido aqui e vai pela ENTRADA do base64: como argumento, nome com acento se perde no locale POSIX da imagem do servidor
local function b64(path)
  local f = io.open(path, 'rb')
  local raw = f and f:read('a')
  if f then f:close() end
  if not raw or raw == '' then return nil end
  local ok, out = pcall(pandoc.pipe, 'base64', {'-w0'}, raw)
  return ok and out:match('^[%w+/=]+$') or nil
end
local seen = {}
-- a imagem do autor -> o `src` que sai, ou nil
local function image(src)
  local s = scheme(src)
  if s == 'data' then return src:lower():find('^%s*data:image/[%w.+-]+[;,]') and src or nil end
  local net = s == 'http' or s == 'https' or (s == '' and src:find('^%s*[/\\][/\\]'))
  if MODE == 'link' then return (net or s == '') and src or nil end
  if seen[src] ~= nil then return seen[src] or nil end
  local out
  if net then
    local ok, r = pcall(pandoc.pipe, 'python3', {'-I', SELF .. '/fetch-image.py', s == '' and 'https:' .. src or src}, '')
    out = ok and r:match('^data:image/[%w.+-]+;base64,[%w+/=]+$') or nil
  elseif s == '' then
    for _, p in ipairs{src, (src:gsub('%%(%x%x)', function(h) return string.char(tonumber(h, 16)) end))} do
      p = p:gsub('^%./', '')
      local mime = EXTS[(p:match('%.(%w+)$') or ''):lower()]
      if mime and listed(p) then local d = b64(DIR .. '/' .. p); if d then out = 'data:' .. mime .. ';base64,' .. d; break end end
    end
  end
  seen[src] = out or false
  return out
end
-- a imagem que não saiu: a da rede vira link; a do pacote, o nome dela entre colchetes (é o que diz ao autor qual arquivo falta)
local function net(src) local s = scheme(src); return s == 'http' or s == 'https' end
local function label(src, alt)
  if net(src) then return alt ~= '' and alt or src end
  return '[' .. (scheme(src) == 'data' and 'data:' or src:sub(1, 200)) .. ']'
end

-- uma etiqueta: `s` a partir do '<' -> fim, fecha?, nome, atributos em ordem, '/>'?; nil = não é etiqueta
local function tag(s, i)
  local close, name, p = s:match('^<(/?)(%a[%w:-]*)()', i)
  if not name then return nil end
  local at = {}
  while true do
    p = s:match('^[%s/]*()', p)
    if s:sub(p, p) == '>' then return p + 1, close == '/', name, at, s:sub(p - 1, p - 1) == '/' end
    local k, q = s:match('^([^%s=/>"\'<]+)()', p)
    if not k then return nil end
    local v, r = s:match('^%s*=%s*"([^"]*)"()', q)
    if not v then v, r = s:match("^%s*=%s*'([^']*)'()", q) end
    if not v then v, r = s:match('^%s*=%s*([^%s>"\'`=<]+)()', q) end
    if not v and s:match('^%s*=', q) then return nil end
    at[#at + 1] = {k, v or ''}; p = r or q
  end
end
-- HTML do autor -> HTML da lista. Cada etiqueta é ESCRITA de novo a partir do que se entendeu dela: o original nunca passa
local function clean(s)
  local out, i = {}, 1
  local function put(x) out[#out + 1] = x end
  while i <= #s do
    local a = s:find('<', i, true)
    if not a then put(esct(s:sub(i))); break end
    put(esct(s:sub(i, a - 1)))
    if s:sub(a, a + 3) == '<!--' then
      local _, e = s:find('-->', a + 4, true); i = (e or #s) + 1
    else
      local e, close, name, at, self = tag(s, a)
      local n = name and name:lower()
      if not e then put('&lt;'); i = a + 1
      elseif not TAGS[n] then if not READY then put(esct(s:sub(a, e - 1))) end; i = e
      elseif close then put('</' .. name .. '>'); i = e
      else
        local r, drop, had = {}, nil, {}
        for _, kv in ipairs(at) do
          local k, v = kv[1], unesc(kv[2])
          local kl = k:lower()
          if v and not had[kl] then
            had[kl] = v
            if n == 'img' and kl == 'src' then
              local u = image(v); if u then r[#r + 1] = 'src="' .. escq(u) .. '"' end
              had.ok = u
            elseif n == 'a' and kl == 'href' then if link_ok(v) then r[#r + 1] = 'href="' .. escq(v) .. '"' end
            else v = attr(k, v); if v then r[#r + 1] = k .. '="' .. escq(v) .. '"' end end
          end
        end
        if n == 'img' and not had.ok then
          local src = had.src or ''
          local l = escq(label(src, had.alt or ''))
          drop = src == '' and '' or net(src) and '<a href="' .. escq(src) .. '">' .. l .. '</a>' or l
        end
        put(drop or '<' .. name .. (#r > 0 and ' ' .. table.concat(r, ' ') or '') .. (self and ' />' or '>')); i = e
      end
    end
  end
  return table.concat(out)
end

local HTML = set('html html4 html5')
local TEX = set('tex latex context')   -- o escritor de HTML só usa daqui a fórmula, que ele mesmo converte
local function raw(ctor)
  return function(el)
    local f = el.format:lower()
    if HTML[f] then return ctor('html', clean(el.text)) end
    if TEX[f] then return nil end
    return {}
  end
end
local function set_attr(el)
  local at, t, ch = el.attr, {}, false   -- pelo `attr`: no pandoc 3.1 o corpo da tabela é uma tabela Lua simples, sem o atalho `attributes`
  if not at then return el end
  for k, v in pairs(at.attributes) do
    local x = attr(k, v)
    if x ~= v then ch = true end
    if x then t[#t + 1] = {k, x} end
  end
  if ch then el.attr = pandoc.Attr(at.identifier, at.classes, t) end
  return el
end
local function cells(rows)
  for _, r in ipairs(rows) do set_attr(r); for _, c in ipairs(r.cells) do set_attr(c) end end
end

local function Image(el)
  local src = el.src
  local u = image(src)
  local alt = pandoc.utils.stringify(el.caption)
  if not u then
    local l = label(src, alt)
    return net(src) and pandoc.Link(l, src) or pandoc.Str(l)
  end
  set_attr(el)
  -- pela extensão o pandoc escolhe <img>, <video> ou <embed>: o que não for claramente figura sai como <img> escrito aqui
  local path = u:gsub('[?#].*$', '')
  if u:find('^data:image/[%w.+-]+;base64,[%w+/=]*$') or EXTS[(path:match('%.(%w+)$') or ''):lower()] and scheme(u) ~= 'data' then el.src = u; return el end
  if MODE == 'only' then return pandoc.Str(label(src, alt)) end
  return pandoc.RawInline('html', clean('<img src="' .. escq(u) .. '" alt="' .. escq(alt) .. '" />'))
end
if MODE == 'only' then return {{Image = Image, RawInline = raw(pandoc.RawInline), RawBlock = raw(pandoc.RawBlock)}} end

return {{
  RawInline = raw(pandoc.RawInline), RawBlock = raw(pandoc.RawBlock), Image = Image,
  Link = function(el)
    if not link_ok(el.target) then return pandoc.Span(el.content) end
    return set_attr(el)
  end,
  Div = set_attr, Span = set_attr, Header = set_attr, Code = set_attr, CodeBlock = set_attr, Figure = set_attr,
  Table = function(t)
    local h, f, bs = t.head, t.foot, t.bodies
    set_attr(t); set_attr(h); cells(h.rows); set_attr(f); cells(f.rows)
    for _, b in ipairs(bs) do set_attr(b); cells(b.head); cells(b.body) end
    t.head, t.foot, t.bodies = h, f, bs
    return t
  end,
  -- do cabeçalho do texto só o que vira palavra na página: `css`, `header-includes` e afins entrariam crus no modelo do pandoc
  Meta = function(m)
    local r = {}
    for _, k in ipairs{'title', 'subtitle', 'date'} do if m[k] then r[k] = pandoc.MetaString(pandoc.utils.stringify(m[k])) end end
    if m.author then
      local a = pandoc.utils.type(m.author) == 'List' and m.author or {m.author}
      r.author = pandoc.MetaList(pandoc.List(a):map(function(x) return pandoc.MetaString(pandoc.utils.stringify(x)) end))
    end
    return pandoc.Meta(r)
  end,
}}
