// Zone de texte en français pour le mode lecture, ajoutée à l'interface d'OpenAvatarChat
// par talk/patch_webui.py. Elle ouvre la session sans micro ni caméra.
;(() => {
  'use strict'

  // La page (Vue + Pinia) garde son état dans des « stores » : on s'en sert tels quels.
  const store = (nom) =>
    document.querySelector('#app')?.__vue_app__?.config.globalProperties.$pinia?._s.get(nom)
  const session = () => store('wsVideoChatStore')
  const avatar = () => session()?.localRendererAvatar
  const connecte = () => session()?.streamState === 'open'
  const avatarCharge = () => (avatar()?._loadPercent ?? 0) >= 1
  const attendre = (condition, secondes) => new Promise((resoudre) => {
    const limite = Date.now() + secondes * 1000
    const voir = () => {
      if (condition()) resoudre(true)
      else if (Date.now() > limite) resoudre(false)
      else setTimeout(voir, 200)
    }
    voir()
  })

  // Ouvre la session dès que la page est prête : l'avatar apparaît sans clic.
  let demarre = false
  const demarrer = async () => {
    const pageChargee = await attendre(
      () => store('appStore')?.avatarAssetsPath && store('visionStore')?.remoteVideoContainerRef, 60)
    if (!pageChargee) return false
    const media = store('mediaStore')
    media.accessDevice = async () => { media.webcamAccessed = true } // ni micro ni caméra
    media.webcamAccessed = true
    await session().startSession()
    demarre = true
    return true
  }

  // ------------------------------------------------------------- zone de texte
  const STYLE = `
    html, body { height: 100%; margin: 0; }
    #app { height: calc(100% - 190px) !important; }
    #app .wrap { height: 100% !important; }
    .chat-input-container, .player-controls, .chat-records-container { display: none !important; }
    #lecture { position: fixed; left: 0; right: 0; bottom: 0; height: 190px; box-sizing: border-box;
      padding: 12px 16px; display: flex; flex-direction: column; gap: 8px; background: #fff;
      border-top: 1px solid #d9d9e3; z-index: 10000; font: 16px/1.4 system-ui, sans-serif; color: #1c1c28; }
    #lecture textarea { flex: 1; min-height: 0; resize: none; padding: 10px; font: inherit; color: inherit;
      background: #fff; border: 2px solid #4c47c9; border-radius: 8px;
      -webkit-user-select: text !important; user-select: text !important; }
    #lecture div { display: flex; align-items: center; gap: 12px; }
    #lecture button { font: inherit; font-weight: 600; padding: 8px 24px; border: 0; border-radius: 8px;
      background: #4c47c9; color: #fff; cursor: pointer; }
    #lecture button:disabled { opacity: .45; cursor: default; }
    #lecture span { color: #55556a; }`

  document.addEventListener('DOMContentLoaded', () => {
    document.head.insertAdjacentHTML('beforeend', `<style>${STYLE}</style>`)
    document.body.insertAdjacentHTML('beforeend', `
      <form id="lecture">
        <textarea aria-label="Texte à lire" placeholder="Écrivez ou collez ici le texte à faire lire par l'avatar…"></textarea>
        <div><button type="submit">Faire lire</button><span role="status">Chargement de l'avatar…</span></div>
      </form>`)
    const formulaire = document.getElementById('lecture')
    const zone = formulaire.querySelector('textarea')
    const etat = formulaire.querySelector('span')
    const bouton = formulaire.querySelector('button')
    const pret = demarrer()
    let envoi = 0 // heure du dernier envoi dont la voix n'a pas encore commencé
    let erreur = ''
    let enCoursEnvoi = false
    let derniereParole = 0
    const parle = () => avatar()?.curState === 'Responding'
    // La page annonce la fin un peu avant le dernier morceau de son : attendre une seconde et demie.
    const enLecture = () => parle() || Date.now() - derniereParole < 1500
    // Un texte à la fois : envoyé pendant une lecture, il la mélangerait ou se perdrait.
    const occupe = () => enCoursEnvoi ||
      (connecte() && (enLecture() || (envoi > 0 && Date.now() - envoi < 20000)))

    const lire = async (texte) => {
      if (!(await pret)) return 'La page ne répond pas : rechargez-la (F5).'
      if (session().streamState === 'closed') await session().startSession() // connexion coupée
      await attendre(() => session().streamState === 'closed' || (connecte() && avatarCharge()), 60)
      if (!connecte() || !avatarCharge()) {
        return 'Pas de connexion : le serveur tourne-t-il ? Un autre onglet est-il ouvert ?'
      }
      session().sendText(texte)
      envoi = Date.now()
      return ''
    }
    formulaire.addEventListener('submit', async (e) => {
      e.preventDefault()
      const texte = zone.value.trim()
      if (!texte || occupe()) return
      erreur = ''
      envoi = 0
      enCoursEnvoi = true
      try {
        erreur = await lire(texte)
      } finally {
        enCoursEnvoi = false
      }
    })
    zone.addEventListener('keydown', (e) => {
      if (e.key === 'Enter' && (e.ctrlKey || e.metaKey)) {
        e.preventDefault()
        formulaire.requestSubmit()
      }
    })

    setInterval(() => {
      if (parle()) {
        envoi = 0
        derniereParole = Date.now()
      }
      let message
      if (erreur) message = erreur
      else if (demarre && session().streamState === 'closed') message = 'Connexion coupée : « Faire lire » la rétablit.'
      else if (connecte() && enLecture()) message = 'Lecture en cours…'
      else if (!connecte() || !avatarCharge()) message = "Chargement de l'avatar…"
      else if (envoi && Date.now() - envoi >= 20000) message = 'Aucun son reçu : regardez les messages du terminal.'
      else if (envoi || enCoursEnvoi) message = 'Préparation de la voix…'
      else message = 'Prêt. Cliquez sur « Faire lire » (ou Ctrl+Entrée).'
      etat.textContent = message
      bouton.disabled = occupe()
    }, 250)
  })
})()
