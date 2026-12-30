.pragma library

var groups = ["All", "Internet", "Office", "Code", "Media", "Games", "Tools", "Windows", "Actions"]
var panels = [
    ["Wi-Fi", "󰖩", "wifi", "wifi network wireless сеть вайфай"],
    ["Bluetooth", "󰂯", "bluetooth", "bt headphones mouse keyboard devices блютуз блютус наушники"],
    ["Calendar", "󰃭", "calendar", "events agenda date календарь"],
    ["Display", "󰍹", "display", "screen brightness monitor яркость экран"],
    ["System controls", "󰒓", "system", "settings volume proxy battery настройки звук"],
    ["Network availability", "󰖟", "netcheck", "whitelist белый список доступность internet network"],
    ["Speed test", "󰓅", "speedtest", "speed bandwidth download upload скорость"],
    ["QR generator", "󰐲", "qr", "qrcode qr code generator png svg link код генератор куар"],
    ["Power menu", "󰐥", "power", "shutdown poweroff shut down reboot restart suspend sleep hibernate питание выключить перезагрузка сон гибернация"],
    ["Keyboard shortcuts", "󰌌", "shortcuts", "keys hotkeys bindings клавиши"]
]
var commands = [
    ["Clipboard history", "󰅍", ["copyq","toggle"], "paste copy буфер"],
    ["Notifications", "󰂚", ["swaync-client","-t"], "swaync уведомления"],
    ["Toggle mute", "󰝟", ["wpctl","set-mute","@DEFAULT_AUDIO_SINK@","toggle"], "audio sound volume звук"],
    ["Toggle microphone", "󰍭", ["wpctl","set-mute","@DEFAULT_AUDIO_SOURCE@","toggle"], "mute mic микрофон"],
    ["Play / pause", "󰐎", ["playerctl","play-pause"], "music media музыка"],
    ["Next track", "󰒭", ["playerctl","next"], "music media"],
    ["Previous track", "󰒮", ["playerctl","previous"], "music media"],
    ["Lock screen", "󰌾", ["hyprlock"], "lock блокировка"]
]
// Use Qt's URL parser only for plausible addresses. A bare number or a decimal
// must stay a query/calculation, even though URL accepts abbreviated IPv4.
function address(query) {
    const text = query.trim()
    if (!text || /[\u0000-\u001f\u007f\\]/.test(text)) return ""
    const explicit = /^https?:\/\//i.test(text)
    if (!explicit && (/\s/.test(text) || /^[a-z][a-z0-9+.-]*:\/\//i.test(text))) return ""
    const raw = text.replace(/^https?:\/\//i, "")
    let host = raw.split(/[/?#]/, 1)[0]
    if (!host || /[@\s%]/.test(host) || host.endsWith(":") && !host.endsWith("::")) return ""
    const suffix = raw.slice(host.length)
    if (!host.startsWith("[") && host.includes(":") && host.indexOf(":") !== host.lastIndexOf(":"))
        host = "[" + host + "]"
    const name = host.replace(/:\d+$/, "").toLowerCase()
    const ipv4 = /^\d+(?:\.\d+){3}$/.test(name)
    if (/^[\d.]+$/.test(name) && (!ipv4 || name.split(".").some(v => Number(v)>255 || String(Number(v)) !== v))) return ""
    const ipv6 = name.startsWith("[") && name.endsWith("]")
    const local = ipv4 || ipv6 || /(^|\.)(localhost|local|lan|home|internal)$/.test(name)
    const port = host.match(/:(\d+)$/)
    if (!explicit && !local && !port && !/\.(?:[a-z\u0080-\uffff]{2,}|xn--[a-z0-9-]+)\.?$/i.test(name)) return ""
    if (!explicit && /^(javascript|file|data|mailto|ftp|ssh|tel|blob|about)$/i.test(name)) return ""
    const scheme = explicit ? text.slice(0,text.indexOf(":")).toLowerCase()
        : port?.[1] === "443" ? "https" : local || port ? "http" : "https"
    try {
        const url = new URL(scheme + "://" + host + suffix)
        if (!url.hostname || url.username || url.password || url.port === "0") return ""
        if (!ipv4 && /^\d+(?:\.\d+){3}$/.test(url.hostname)) return ""
        return url.href
    } catch (e) { return "" }
}

function category(c) {
    if (c.includes("Game")) return "Games"
    if (c.includes("Development") || c.includes("IDE")) return "Code"
    if (c.includes("Office") || c.includes("Education")) return "Office"
    if (c.some(v=>["Audio","Video","AudioVideo","Graphics","Photography"].includes(v))) return "Media"
    if (c.includes("Network") || c.includes("WebBrowser")) return "Internet"
    return "Tools"
}
function plain(s) {
    return s.toLowerCase().normalize("NFKD").replace(/[\u0300-\u036f]/g,"")
}
function layout(s) {
    const ru="йцукенгшщзхъфывапролджэячсмитьбю"
    const en="qwertyuiop[]asdfghjkl;'zxcvbnm,."
    return s.replace(/[а-я]/g, c=>en[ru.indexOf(c)]||c)
}
function score(text,word) {
    const exact=text.indexOf(word)
    if(exact===0) return text===word ? 0 : 1
    if(exact>0) return (text[exact-1]===" " ? 2 : 4)+Math.min(1,exact*.01)
    let at=-1, gaps=0
    for(let i=0;i<word.length;i++){
        const next=text.indexOf(word[i],at+1)
        if(next<0)return Infinity
        gaps+=next-at-1
        at=next
    }
    return 12+gaps*.15
}
function rank(row, words) {
    let n=0
    for (const word of words) {
        n+=Math.min(score(row.name,word),row.tags.includes(word)?6:Infinity)
        if (!isFinite(n)) break
    }
    return n
}
function search(rows, query) {
    const q=plain(query)
    if(!q) return rows
    const words=q.split(/\s+/), alt=layout(q), altWords=alt===q?null:alt.split(/\s+/)
    const found=[]
    for(const row of rows) {
        let n=rank(row,words)
        if(altWords) n=Math.min(n,rank(row,altWords)+.25)
        if(isFinite(n)) found.push({row,n})
    }
    return found.sort((a,b)=>a.n-b.n).map(v=>v.row)
}

// A bounded arithmetic grammar. Input never becomes JS or a shell command.
function value(raw) {
    if(raw.length>120) return ""
    const s=raw.toLowerCase().replace(/^=\s*/,"").replace(/,/g,".").replace(/×/g,"*").replace(/÷/g,"/")
    const units=[
        {mm:.001,cm:.01,m:1,km:1000,ft:.3048,in:.0254,mi:1609.344},
        {mg:.001,g:1,kg:1000,lb:453.59237,oz:28.349523125},
        {s:1,min:60,h:3600,d:86400},
        {b:1,kb:1000,mb:1e6,gb:1e9,tb:1e12,kib:1024,mib:1048576,gib:1073741824}
    ]
    function fmt(n){return isFinite(n)?String(Number(n.toPrecision(12))):""}
    const m=s.match(/^([+-]?\d+(?:\.\d+)?)\s*°?([a-z]+)\s+(?:to|in|->)\s*°?([a-z]+)$/)
    if(m){
        const x=Number(m[1]),a=m[2],b=m[3]
        if(a==="c"&&b==="f")return fmt(x*1.8+32)+" °F"
        if(a==="f"&&b==="c")return fmt((x-32)/1.8)+" °C"
        for (const u of units) if(typeof u[a]==="number"&&typeof u[b]==="number") return fmt(x*u[a]/u[b])+" "+b
        return ""
    }
    const p=s.match(/^(\d+(?:\.\d+)?)%\s*of\s*(\d+(?:\.\d+)?)$/)
    if(p) return fmt(Number(p[1])*Number(p[2])/100)
    if(!/^[\d\s.+*/()^%-]+$/.test(s)||(!/[+*/^%-]/.test(s)&&raw[0]!=="="))return ""
    const t=s.match(/\d+(?:\.\d*)?|\.\d+|[^\s]/g)||[]
    let i=0
    function unary(){
        if(t[i]==="-"){i++;return -unary()}
        if(t[i]==="+"){i++;return unary()}
        let v
        if(t[i]==="("){i++;v=sum();if(t[i++]!==")")return NaN}
        else v=Number(t[i++])
        if(t[i]==="%"){i++;v/=100}
        if(t[i]==="^"){i++;v=Math.pow(v,unary())}
        return v
    }
    function product(){
        let v=unary()
        while(t[i]==="*"||t[i]==="/"){const op=t[i++],r=unary();v=op==="*"?v*r:v/r}
        return v
    }
    function sum(){
        let v=product()
        while(t[i]==="+"||t[i]==="-"){const op=t[i++],r=product();v=op==="+"?v+r:v-r}
        return v
    }
    const n=sum()
    return i===t.length?fmt(n):""
}

function currency(query) {
    const aliases = {"$":"USD", "€":"EUR", "₽":"RUB", "£":"GBP", "руб":"RUB", "рубли":"RUB", "доллар":"USD", "долларов":"USD", "евро":"EUR", "юань":"CNY", "юаней":"CNY"}
    const s = query.trim().toLowerCase()
    const m = s.match(/^([+-]?(?:\d+(?:[.,]\d+)?|[.,]\d+))\s*([a-zа-яё]{3,8}|[$€₽£])\s*(?:to|in|в|->|=)\s*([a-zа-яё]{3,8}|[$€₽£])$/i)
    if (!m) return null
    const resolve = v => aliases[v] || (/^[a-z]{3}$/.test(v) ? v.toUpperCase() : "")
    const base=resolve(m[2]), quote=resolve(m[3]), amount=Number(m[1].replace(",", "."))
    if(!base || !quote || !isFinite(amount) || Math.abs(amount)>1e15) return null
    return {base,quote,amount,key:base+"/"+quote}
}
