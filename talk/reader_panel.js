// Zone de texte en français pour le mode lecture, ajoutée à l'interface d'OpenAvatarChat
// par talk/patch_webui.py. Elle ouvre la session sans micro ni caméra, et permet de choisir le
// visage (en envoyant une photo) et la voix (routes /faceto3d/ de talk/studio_client_handler.py).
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

  // Échange avec le serveur : sans corps, une lecture ; avec, un envoi.
  const api = async (route, corps, type = 'application/json') => {
    const reponse = await fetch(`/faceto3d/${route}`, corps === undefined ? {} : {
      method: 'POST', body: corps, headers: { 'X-Faceto3d': '1', 'Content-Type': type },
    })
    const retour = await reponse.json().catch(() => ({}))
    if (!reponse.ok) throw new Error(retour.message || `Erreur ${reponse.status} du serveur.`)
    return retour
  }

  // ------------------------------------------------------------- zone de texte
  const STYLE = `
    html, body { height: 100%; margin: 0; }
    #app { height: calc(100% - 240px) !important; }
    #app .wrap { height: 100% !important; }
    .chat-input-container, .player-controls, .chat-records-container { display: none !important; }
    #lecture { position: fixed; left: 0; right: 0; bottom: 0; height: 240px; box-sizing: border-box;
      padding: 12px 16px; display: flex; flex-direction: column; gap: 8px; background: #fff;
      border-top: 1px solid #d9d9e3; z-index: 10000; font: 16px/1.4 system-ui, sans-serif; color: #1c1c28; }
    #lecture textarea { flex: 1; min-height: 0; resize: none; padding: 10px; font: inherit; color: inherit;
      background: #fff; border: 2px solid #4c47c9; border-radius: 8px;
      -webkit-user-select: text !important; user-select: text !important; }
    #lecture div { display: flex; align-items: center; gap: 12px; }
    #lecture button { font: inherit; font-weight: 600; padding: 8px 24px; border: 0; border-radius: 8px;
      background: #4c47c9; color: #fff; cursor: pointer; }
    #lecture button:disabled { opacity: .45; cursor: default; }
    #lecture button.secondaire { background: #ececfb; color: #2b2870; padding: 6px 14px; }
    #lecture div.reglages { flex-wrap: wrap; row-gap: 4px; }
    #lecture label { display: flex; align-items: center; gap: 6px; }
    #lecture select { font: inherit; color: inherit; background: #fff; max-width: 16em; padding: 5px 8px;
      border: 1px solid #b9b9cc; border-radius: 8px; }
    #lecture span { color: #55556a; }`

  document.addEventListener('DOMContentLoaded', () => {
    document.head.insertAdjacentHTML('beforeend', `<style>${STYLE}</style>`)
    document.body.insertAdjacentHTML('beforeend', `
      <form id="lecture">
        <div class="reglages">
          <label>Visage <select id="visage" disabled></select></label>
          <button type="button" class="secondaire" id="ajouter">Ajouter une photo…</button>
          <input type="file" id="photo" accept="image/jpeg,image/png,image/webp" hidden>
          <label>Voix <select id="voix" disabled></select></label>
          <span id="creation" role="status"></span>
        </div>
        <textarea aria-label="Texte à lire" placeholder="Écrivez ou collez ici le texte à faire lire par l'avatar…"></textarea>
        <div><button type="submit">Faire lire</button><span id="etat" role="status">Chargement de l'avatar…</span></div>
      </form>`)
    const formulaire = document.getElementById('lecture')
    const zone = formulaire.querySelector('textarea')
    const etat = document.getElementById('etat')
    const bouton = formulaire.querySelector('button[type=submit]')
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

    // ----------------------------------------------------------- visage et voix
    const visage = document.getElementById('visage')
    const voix = document.getElementById('voix')
    const ajouter = document.getElementById('ajouter')
    const fichier = document.getElementById('photo')
    const creation = document.getElementById('creation')

    const remplir = (liste, choisi, elements) => {
      liste.replaceChildren(...elements.map((e) => new Option(e.nom, e.id, false, e.id === choisi)))
      liste.disabled = false
    }
    // Changer de visage recharge la page : le texte saisi est conservé.
    zone.value = sessionStorage.getItem('faceto3d-texte') ?? ''
    zone.addEventListener('input', () => sessionStorage.setItem('faceto3d-texte', zone.value))
    const recharger = () => location.reload()

    const suivre = async () => { // pendant la création d'un visage
      ajouter.disabled = visage.disabled = true
      for (;;) {
        const c = (await api('etat').catch(() => null))?.creation
        if (c?.etat === 'finie') {
          if (occupe()) creation.textContent = 'Visage prêt : il s’affichera à la fin de la lecture.'
          await attendre(() => !occupe(), 3600)
          return recharger()
        }
        if (c && c.etat !== 'en cours') {
          creation.textContent = c.message
          break
        }
        if (c) creation.textContent = `Création du visage… ${c.secondes} s (quelques minutes)`
        await new Promise((resoudre) => setTimeout(resoudre, 1000))
      }
      ajouter.disabled = visage.disabled = false
    }

    const signaler = (e) => { creation.textContent = e.message }
    api('etat').then((reglages) => {
      remplir(visage, reglages.visage, reglages.visages)
      remplir(voix, reglages.voixChoisie, reglages.voix)
      if (reglages.creation.etat === 'en cours') suivre()
    }).catch(signaler)

    visage.addEventListener('change', () =>
      api('visage', JSON.stringify({ id: visage.value })).then(recharger, signaler))
    voix.addEventListener('change', () =>
      api('voix', JSON.stringify({ id: voix.value }))
        .then(() => { creation.textContent = 'Voix changée : « Faire lire » pour l’entendre.' }, signaler))
    ajouter.addEventListener('click', () => fichier.click())
    fichier.addEventListener('change', async () => {
      const photo = fichier.files[0]
      fichier.value = '' // pour pouvoir renvoyer la même photo
      if (!photo) return
      ajouter.disabled = true
      creation.textContent = 'Envoi de la photo…'
      try {
        await api(`photo?nom=${encodeURIComponent(photo.name)}`, photo, 'application/octet-stream')
        suivre()
      } catch (e) {
        signaler(e)
        ajouter.disabled = false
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
