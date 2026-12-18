///|
/// Offline heuristic decider (ported from freefall/decide/local.py).
/// No network, instant, deliberately conservative.
let risky_words : Array[String] = [
  "send", "sends", "sending", "sent", "submit", "submits", "submitting", "submission",
  "submissions", "reply", "replies", "replying", "forward", "forwards", "forwarding",
  "publish", "publishes", "publishing", "post", "posts", "posting", "tweet", "tweets",
  "tweeting", "delete", "deletes", "deleting", "deletion", "deletions", "remove",
  "removes", "removing", "removal", "erase", "erases", "erasing", "erasure", "trash",
  "trashes", "trashing", "permanently", "uninstall", "uninstalls", "uninstalling",
  "format", "buy", "buys", "buying", "purchase", "purchases", "purchasing", "pay",
  "pays", "paying", "payment", "payments", "checkout", "transfer", "transfers", "transferring",
  "wire", "wires", "password", "passwords", "passcode", "passcodes", "passphrase",
  "passphrases", "credential", "credentials", "unsubscribe", "unsubscribes", "unsubscribing",
  "login", "logins", "resend", "resends", "resending",
]

///|
let risky_phrases : Array[String] = [
  "rm -rf", "rm -fr", "drop table", "order now", "api key", "secret key", "private key",
  "sign in", "signing in", "log in", "logging in", "cancel subscription", "cancel my subscription",
  "cancel the subscription", "empty trash", "empty the trash", "place an order",
  "place order", "place the order", "place your order",
]

///|
let risky_plain_i18n : Array[String] = [
  // es / fr / de / pt / ru common forms
  "envía", "enviar", "envia", "manda", "mandar", "borra", "borrar", "elimina", "eliminar",
  "compra", "comprar", "paga", "pagar", "publica", "publicar", "transfiere", "transferir",
  "suprimir", "contraseña", "iniciar sesión", "envoie", "envoyer", "supprime",
  "supprimer", "efface", "effacer", "achète", "acheter", "paie", "payer", "publie",
  "publier", "transfère", "transférer", "virement", "soumettre", "retirer", "paiement",
  "mot de passe", "se connecter", "connexion", "se désabonner", "désabonner", "commander",
  "sende", "senden", "lösche", "löschen", "kaufe", "kaufen", "bezahle", "bezahlen",
  "veröffentliche", "überweise", "absenden", "zahlung", "passwort", "anmelden",
  "einloggen", "abbestellen", "bestellen", "envie", "apague", "apagar", "exclua",
  "excluir", "compre", "pague", "publique", "transfira", "senha", "pagamento", "finalizar compra",
  // ar / hi / zh / ja / ko
   "أرسل", "ارسل", "احذف", "امسح", "اشتر", "ادفع", "انشر",
  "حذف", "إرسال", "ارسال", "دفع", "شراء", "نشر", "إزالة",
  "ازالة", "حوالة", "كلمة المرور", "كلمات المرور",
  "كلمة السر", "تسجيل الدخول", "إلغاء الاشتراك",
  "الغاء الاشتراك", "भेज", "हटा", "मिटा", "डिलीट",
  "खरीद", "भुगतान", "सबमिट", "पासवर्ड",
  "लॉग इन", "लॉगिन", "साइन इन", "सदस्यता रद्द",
  "发送", "删除", "购买", "付款", "支付", "发布", "转账", "提交",
  "登录", "登入", "密码", "退订", "取消订阅", "下单", "移除", "清空回收站",
  "清空废纸篓", "發送", "刪除", "購買", "轉帳", "密碼", "取消訂閱",
  "送信", "送って", "削除", "購入", "支払", "投稿", "送金", "提出",
  "ログイン", "サインイン", "パスワード", "配信停止", "購読解除",
  "登録解除", "注文する", "注文を確定", "注文確定", "消去", "보내",
  "전송", "삭제", "구매", "결제", "게시", "송금", "제출", "로그인",
  "비밀번호", "구독 취소", "구독취소", "수신 거부", "수신거부",
  "주문하", "주문 확정", "지우기", "제거", "탈퇴", "보냈", "보낼",
  "삭제하", "구입", "송신",
  // ru
   "отправь", "отправить", "удали", "удалить", "купи",
  "купить", "оплати", "оплатить", "опубликуй", "опубликовать",
  "переведи", "перевести", "отправка", "удаление",
  "стереть", "оплата", "пароль", "войти", "вход", "отписаться",
  "заказать", "оформить заказ", "отправьте", "удалите",
  "оплатите", "пароли", "пароля", "паролем", "войдите",
  "отпишитесь", "отписка",
]

///|
let mild_words : Array[String] = [
  "save", "download", "install", "accept", "allow", "share", "invite", "reply", "forward",
  "close", "quit",
]

///|
let imperative_words : Array[String] = [
  "open", "search", "click", "go", "find", "show", "type", "scroll", "close", "play",
  "send", "write", "move", "start", "stop", "please", "help", "freefall", "let",
  "can", "could",
]

///|
let imperative_plain_i18n : Array[String] = [
  "abre", "abrir", "busca", "buscar", "haz clic", "pulsa", "escribe", "muestra",
  "cierra", "encuentra", "por favor", "ouvre", "ouvrir", "cherche", "écris", "montre",
  "va sur", "ferme", "trouve", "öffne", "öffnen", "suche", "klick", "klicke", "tippe",
  "schreib", "schreibe", "zeig", "zeige", "geh zu", "schließe", "finde", "bitte",
  "abra", "pesquise", "busque", "digite", "escreva", "mostre", "vá para", "feche",
  "encontre", "открой", "найди", "нажми", "напиши", "введи",
  "покажи", "перейди", "закрой", "пожалуйста", "打开",
  "搜索", "查找", "点击", "输入", "显示", "关闭", "開いて", "検索",
  "探して", "クリック", "入力", "表示", "閉じて", "ください", "열어",
  "검색", "찾아", "클릭", "입력", "보여", "닫아", "주세요", "افتح",
  "ابحث", "اضغط", "انقر", "اكتب", "اعرض", "اذهب", "أغلق",
  "من فضلك", "खोलो", "खोलें", "खोजो", "खोजें",
  "क्लिक", "लिखो", "लिखें", "दिखाओ", "दिखाएं",
  "कृपया",
]

///|
/// Lowercase, with underscores read as spaces (so `send_button` finds "send").
pub fn normalize_text(text : String) -> String {
  let sb = StringBuilder()
  for c in text.to_lower().to_array() {
    if c == '_' {
      sb.write_char(' ')
    } else {
      sb.write_char(c)
    }
  }
  sb.to_string()
}

///|
/// ASCII alphanumeric word tokens plus contiguous non-ASCII runs.
fn word_tokens(norm : String) -> Array[String] {
  let cs = norm.to_array()
  let out : Array[String] = []
  let mut i = 0
  while i < cs.length() {
    while i < cs.length() && !is_ascii_alnum(cs[i]) && cs[i].to_int() < 128 {
      i += 1
    }
    let start = i
    if i < cs.length() && cs[i].to_int() >= 128 {
      while i < cs.length() && cs[i].to_int() >= 128 && !is_ws(cs[i]) {
        i += 1
      }
    } else {
      while i < cs.length() && is_ascii_alnum(cs[i]) {
        i += 1
      }
    }
    if i > start {
      let sb = StringBuilder()
      for j in start..<i {
        sb.write_char(cs[j])
      }
      out.push(sb.to_string())
    }
  }
  out
}

///|
fn flat_words(norm : String) -> String {
  let tokens = word_tokens(norm)
  let sb = StringBuilder()
  sb.write_char(' ')
  for t in tokens {
    sb.write_string(t)
    sb.write_char(' ')
  }
  sb.to_string()
}

///|
fn risky_match(text : String) -> Bool {
  let norm = normalize_text(text)
  for tok in word_tokens(norm) {
    if risky_words.contains(tok) {
      return true
    }
  }
  let flat = flat_words(norm)
  for p in risky_phrases {
    if flat.contains(" " + p + " ") {
      return true
    }
  }
  for p in risky_plain_i18n {
    if norm.contains(p.to_lower()) {
      return true
    }
  }
  false
}

///|
pub fn is_risky(text : String) -> Bool {
  risky_match(text)
}

///|
pub fn is_imperative(text : String) -> Bool {
  let norm = normalize_text(text)
  for tok in word_tokens(norm) {
    if imperative_words.contains(tok) {
      return true
    }
  }
  for p in imperative_plain_i18n {
    if norm.contains(p.to_lower()) {
      return true
    }
  }
  false
}

///|
/// 0 .. 4 (normalized to 0..1 by dividing by 4).
pub fn risk_level(text : String) -> Double {
  if is_risky(text) {
    return 4.0
  }
  let norm = normalize_text(text)
  for tok in word_tokens(norm) {
    if mild_words.contains(tok) {
      return 2.0
    }
  }
  0.0
}

///|
/// Normalized 0..1 risk score (same scale as the gate threshold 0.6).
pub fn risk_score(text : String) -> Double {
  risk_level(text) / 4.0
}

///|
pub fn has_line_break_text(text : String) -> Bool {
  for c in text.to_array() {
    if c == '\n' || c == '\r' || c == '\x0b' || c == '\x0c' {
      return true
    }
  }
  false
}

///|
/// Dangerous shell text a model might type into a terminal: denied by the gate.
pub fn dangerous_shell_text(text : String) -> Bool {
  let low = normalize_text(text)
  let flat = flat_words(low)
  // Shell words keep flags intact (split on whitespace only).
  let shell_toks = split_words(low)
  let mut si = 0
  while si < shell_toks.length() {
    if shell_toks[si] == "rm" {
      let mut has_r = false
      let mut has_f = false
      let mut j = si + 1
      while j < shell_toks.length() && shell_toks[j].has_prefix("-") {
        if shell_toks[j].contains("r") {
          has_r = true
        }
        if shell_toks[j].contains("f") {
          has_f = true
        }
        j += 1
      }
      if has_r && has_f {
        return true
      }
    }
    si += 1
  }
  let toks = word_tokens(low)
  if toks.contains("sudo") ||
    toks.contains("mkfs") ||
    flat.contains(" dd if=") ||
    low.contains(":(){") ||
    flat.contains(" diskutil erase") ||
    flat.contains(" csrutil disable") ||
    flat.contains(" shutdown ") ||
    flat.contains(" stop computer") ||
    flat.contains(" restart computer") {
    return true
  }
  // Remote script piped into a shell or interpreter.
  let has_fetch = toks.contains("curl") || toks.contains("wget")
  let has_shell = toks.contains("sh") ||
    toks.contains("bash") ||
    toks.contains("zsh") ||
    toks.contains("fish") ||
    toks.contains("powershell") ||
    toks.contains("pwsh") ||
    toks.contains("python") ||
    toks.contains("python3") ||
    toks.contains("perl") ||
    toks.contains("node")
  if has_fetch &&
    has_shell &&
    (low.contains("|") || low.contains("$(") || low.contains("<(")) {
    return true
  }
  if toks.contains("powershell") || toks.contains("pwsh") {
    for t in toks {
      if t == "encodedcommand" ||
        t == "enc" ||
        (t.has_prefix("e") && t.length() <= 3 && t != "e") {
        return true
      }
    }
  }
  false
}

///|
/// "deny" | "confirm" | "" for another agent launch inside typed text.
pub fn starts_agent(text : String) -> String {
  let low = normalize_text(text)
  let flat = flat_words(low)
  let mentions = flat.contains(" freefall run ") ||
    flat.contains(" kb run ") ||
    low.has_prefix("freefall run ") ||
    low.has_prefix("kb run ")
  if !mentions {
    return ""
  }
  let checks_off = flat.contains(" no tap") ||
    flat.contains(" no confirm") ||
    flat.contains(" yes live")
  if checks_off {
    "deny"
  } else {
    "confirm"
  }
}
