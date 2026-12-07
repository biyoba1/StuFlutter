// Только публичная конфигурация собственного проекта.
const config = {
  supabaseUrl: 'https://hrehlbrtngybrxpldant.supabase.co',
  supabaseKey: 'sb_publishable_0OD_VkwYjCIkgZo0ghoU4g_l4oS8sbn',
  firebase: {
    apiKey: 'AIzaSyA4983eqcZ8MrZQ9lRF4MWVFnVPUiHtFLQ',
    authDomain: 'studyflutter-6a402.firebaseapp.com',
    projectId: 'studyflutter-6a402',
    storageBucket: 'studyflutter-6a402.firebasestorage.app',
    messagingSenderId: '188817309892',
    appId: '1:188817309892:web:b7044f3e8bdd028891c991',
    databaseURL: 'https://studyflutter-6a402-default-rtdb.europe-west1.firebasedatabase.app',
  },
  oauthServer: '',
};
const $ = id => document.getElementById(id);
const mode = $('mode'), demo = $('demo'), form = $('student-form');
const methods = {
  'supabase-manual': 'select() и insert()',
  'supabase-live': 'select() и insert() + подписка postgres_changes',
  'firebase-manual': 'get() и push()',
  'firebase-live': 'push() + подписка onValue()',
};
const query = new URLSearchParams(location.search);
mode.value = Object.hasOwn(methods, query.get('mode')) ? query.get('mode') : 'supabase-manual';
demo.checked = query.get('cloud') === '0';
const providers = {github:'GitHub', google:'Google', yandex:'Яндекс ID', vk:'VK ID'};
const externalProviders = new Set(['yandex','vk']);
let adapter, user, stopAuth, stopData, version = 0, view = 0, readNumber = 0;
let emailBusy = false;
const cloud = new Map();

function localAdapter(service) {
  const key = 'students-lab:' + service + ':';
  const rows = () => Object.keys(localStorage).filter(k => k.startsWith(key))
    .map(k => JSON.parse(localStorage.getItem(k))).sort((a,b) => b.created - a.created);
  let listener = () => {};
  return {
    observe(fn) { listener = fn; fn(sessionStorage.getItem(key)); return () => {}; },
    login(provider) { const name = 'Учебный профиль · ' + providers[provider]; sessionStorage.setItem(key,name); listener(name); },
    logout() { sessionStorage.removeItem(key); listener(null); },
    read: rows,
    add(row) { localStorage.setItem(key + crypto.randomUUID(), JSON.stringify({...row,created:Date.now()})); },
    live(update) {
      const receive = e => { if (!e.key || e.key.startsWith(key)) update(rows()); };
      addEventListener('storage',receive);
      update(rows());
      return () => removeEventListener('storage',receive);
    },
  };
}

async function makeSupabase() {
  if (!config.supabaseUrl || !config.supabaseKey) throw new Error('Укажите URL и публичный ключ Supabase в config.');
  const {createClient} = await import('https://esm.sh/@supabase/supabase-js@2');
  const client = createClient(config.supabaseUrl, config.supabaseKey, {
    auth:{flowType:'pkce',detectSessionInUrl:true},
  });
  const {error} = await client.auth.initialize();
  const table = () => client.from('lab_students');
  return {
    authError: error,
    observe(fn) {
      const {data} = client.auth.onAuthStateChange((_event,session) => {
        const u = session?.user;
        const meta = u?.user_metadata;
        fn(u ? {id:u.id, name:meta.full_name || meta.name || meta.user_name || u.email || 'Пользователь'} : null);
      });
      return () => data.subscription.unsubscribe();
    },
    async login(provider) {
      const {error} = await client.auth.signInWithOAuth({provider,options:{redirectTo:returnUrl()}});
      if (error) throw error;
    },
    async email(email,password,signup) {
      const {data,error} = signup
        ? await client.auth.signUp({email,password,options:{emailRedirectTo:returnUrl()}})
        : await client.auth.signInWithPassword({email,password});
      if (error) throw error;
      return signup && !data.session;
    },
    async logout() { const {error} = await client.auth.signOut({scope:'local'}); if (error) throw error; },
    async read() {
      const {data,error} = await table().select('name,major,gradYear').order('id',{ascending:false}).limit(100);
      if (error) throw error;
      return data;
    },
    async add(row) { const {error} = await table().insert(row); if (error) throw error; },
    live(_update,reject,refresh) {
      const channel = client.channel('lab-students-' + crypto.randomUUID())
        .on('postgres_changes',{event:'*',schema:'public',table:'lab_students'},refresh)
        .subscribe((state,error) => {
          if (state === 'SUBSCRIBED') refresh();
          if (state === 'CHANNEL_ERROR' || state === 'TIMED_OUT') reject(error || new Error(state));
        });
      return () => { void client.removeChannel(channel); };
    },
  };
}

async function makeFirebase() {
  if (!config.firebase.apiKey) throw new Error('Вставьте firebaseConfig своего Web App.');
  if (!config.firebase.databaseURL) throw new Error('Firebase Web App подключён. Укажите databaseURL из Realtime Database.');
  const base = 'https://www.gstatic.com/firebasejs/13.1.0/firebase-';
  const [app,auth,db] = await Promise.all(['app','auth','database'].map(name => import(base + name + '.js')));
  const firebase = app.initializeApp(config.firebase);
  const session = auth.getAuth(firebase);
  session.languageCode = 'ru';
  const students = db.ref(db.getDatabase(firebase),'lab_students');
  const latest = db.query(students,db.limitToLast(100));
  const rows = snapshot => {
    const list = [];
    snapshot.forEach(child => { list.push(child.val()); });
    return list.reverse();
  };
  const profile = u => u ? {
    id: u.uid,
    name: u.displayName || u.providerData.find(p => p.displayName)?.displayName || u.email || 'Пользователь',
    githubLinked: u.providerData.some(p => p.providerId === 'github.com'),
  } : null;
  return {
    observe(fn,reject) {
      return auth.onIdTokenChanged(session,u => fn(profile(u)),reject);
    },
    async linkGithub() {
      const current = session.currentUser;
      if (!current) throw new Error('Сначала войдите в Firebase.');
      const {user} = await auth.linkWithPopup(current,new auth.GithubAuthProvider());
      return profile(user);
    },
    async login(provider) {
      const options = {
        github: () => new auth.GithubAuthProvider(),
        google: () => new auth.GoogleAuthProvider(),
      };
      await auth.signInWithPopup(session,options[provider]());
    },
    custom: token => auth.signInWithCustomToken(session,token),
    logout: () => auth.signOut(session),
    read: async () => rows(await db.get(latest)),
    add: row => db.push(students,row),
    live: (update,reject) => db.onValue(latest,snapshot => update(rows(snapshot)),reject),
  };
}

function returnUrl() {
  const url = new URL(location.pathname,location.href);
  url.searchParams.set('cloud','1');
  url.searchParams.set('mode',mode.value);
  return url.href;
}

function render(rows) {
  $('student-list').replaceChildren(...rows.map(row => {
    const li = document.createElement('li');
    li.textContent = row.name + ' — ' + row.major + ', выпуск ' + row.gradYear;
    return li;
  }));
  $('data-status').textContent = rows.length ? 'Записей: ' + rows.length : 'Список пока пуст.';
}

async function read() {
  const current = view, request = ++readNumber;
  try {
    const rows = await adapter.read();
    if (current === view && request === readNumber) render(rows);
  } catch (error) {
    if (current === view && request === readNumber) $('data-status').textContent = error.message;
  }
}

function showUser(next) {
  $('link-github').hidden = !adapter?.linkGithub || !next || next.githubLinked;
  if (next && user && next.id && next.id === user.id) {
    user = next;
    $('username').textContent = next.name;
    return;
  }
  user = next;
  stopData?.();
  stopData = undefined;
  const current = ++view;
  const emailAvailable = !!adapter?.email;
  $('login').hidden = !!user || emailAvailable;
  $('email-form').hidden = !!user || !emailAvailable;
  $('account').hidden = $('students').hidden = !user;
  $('student-list').replaceChildren();
  $('username').textContent = user?.name || user || '';
  if (emailAvailable && !emailBusy) $('status').textContent = user
    ? 'Вы вошли. Данные сохраняются в Supabase.'
    : 'Войдите по email или создайте аккаунт. После регистрации подтвердите почту.';
  if (!user) return;
  $('data-status').textContent = 'Загрузка…';
  if (mode.value.endsWith('-live')) {
    stopData = adapter.live(
      rows => { if (current === view) { readNumber++; render(rows); } },
      error => { if (current === view) $('data-status').textContent = 'Подписка: ' + error.message; },
      () => { if (current === view) void read(); },
    );
  } else void read();
}

function updateLoginButtons() {
  const externalAvailable = mode.value.startsWith('firebase-') && (demo.checked || config.oauthServer);
  for (const button of $('login').querySelectorAll('button[data-provider]')) {
    button.disabled = !adapter || (externalProviders.has(button.dataset.provider) && !externalAvailable);
  }
}

async function connect() {
  const current = ++version;
  stopAuth?.();
  $('email-form').reset();
  showUser(null);
  adapter = undefined;
  updateLoginButtons();
  const service = mode.value.split('-')[0];
  $('method').textContent = methods[mode.value];
  $('status').textContent = 'Подключение…';
  try {
    if (!demo.checked && !cloud.has(service)) {
      const pending = service === 'supabase' ? makeSupabase() : makeFirebase();
      cloud.set(service,pending);
      pending.catch(() => cloud.delete(service));
    }
    const instance = demo.checked ? localAdapter(service) : await cloud.get(service);
    if (current !== version) return;
    adapter = instance;
    updateLoginButtons();
    const status = $('status');
    status.textContent = demo.checked ? 'Учебные данные этого браузера. Кнопки имитируют вход.'
      : service === 'supabase' ? 'Войдите по email или создайте аккаунт. После регистрации подтвердите почту.' : 'Облачный режим';
    if (!demo.checked && service === 'supabase') {
      const fragment = new URLSearchParams(location.hash.slice(1));
      const detail = query.get('error_description') || fragment.get('error_description')
        || query.get('error_code') || fragment.get('error_code') || adapter.authError?.message;
      if (detail) status.textContent = 'Вход через Supabase не завершён. ' + detail;
    }
    stopAuth = adapter.observe(next => { if (current === version) showUser(next); },
      error => { if (current === version) $('status').textContent = error.message; });
  } catch (error) {
    if (current === version) $('status').textContent = error.message;
  }
}

async function externalLogin(provider) {
  if (!config.oauthServer) throw new Error('Укажите адрес OAuth-сервера в config.');
  const verifier = crypto.randomUUID() + crypto.randomUUID();
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(verifier));
  const challenge = btoa(String.fromCharCode(...new Uint8Array(digest))).replaceAll('+','-').replaceAll('/','_').replace(/=+$/,'');
  sessionStorage.setItem('oauth-verifier',verifier);
  const url = new URL('/login/' + provider,config.oauthServer);
  url.searchParams.set('challenge',challenge);
  location.assign(url);
}

async function finishExternal() {
  const code = query.get('ticket');
  if (query.has('oauth_error')) {
    history.replaceState(null,'',returnUrl());
    sessionStorage.removeItem('oauth-verifier');
    throw new Error('Провайдер отклонил вход или вход был отменён.');
  }
  if (!code) return;
  history.replaceState(null,'',returnUrl());
  const verifier = sessionStorage.getItem('oauth-verifier');
  sessionStorage.removeItem('oauth-verifier');
  if (!verifier || !adapter?.custom) throw new Error('Начните вход заново с этой вкладки в режиме Firebase.');
  const response = await fetch(new URL('/exchange',config.oauthServer),{
    method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({ticket:code,verifier}),
  });
  if (!response.ok) throw new Error('Не удалось завершить вход. Попробуйте ещё раз.');
  await adapter.custom((await response.json()).token);
}

$('login').onclick = async event => {
  const provider = event.target.dataset.provider;
  if (!provider || event.target.disabled || !adapter) return;
  try {
    if (!demo.checked && externalProviders.has(provider)) {
      await externalLogin(provider);
    } else {
      await adapter.login(provider);
      if (adapter?.linkGithub) $('status').textContent = 'Облачный режим';
    }
  } catch (error) {
    $('status').textContent = provider === 'github' && error.code === 'auth/account-exists-with-different-credential'
      ? 'Этот email уже зарегистрирован в Firebase. Войдите прежним способом, например через Google, и нажмите «Привязать GitHub».'
      : error.message;
  }
};

async function loginEmail(signup) {
  const emailForm = $('email-form');
  if (emailBusy || !emailForm.reportValidity() || !adapter?.email) return;
  const selected = version, currentAdapter = adapter;
  const values = new FormData(emailForm), buttons = emailForm.querySelectorAll('button');
  emailBusy = true;
  buttons.forEach(button => { button.disabled = true; });
  $('status').textContent = signup ? 'Создание аккаунта…' : 'Вход…';
  try {
    const confirm = await currentAdapter.email(values.get('email').trim(),values.get('password'),signup);
    if (selected !== version) return;
    emailForm.elements.password.value = '';
    $('status').textContent = confirm
      ? 'Аккаунт создан. Подтвердите email по ссылке из письма, затем войдите.' : 'Вы вошли. Данные сохраняются в Supabase.';
  } catch (error) {
    if (selected === version) $('status').textContent = ({
      invalid_credentials: 'Неверный email или пароль.',
      email_not_confirmed: 'Подтвердите email по ссылке из письма, затем войдите.',
      over_email_send_rate_limit: 'Слишком много писем. Подождите перед повторной регистрацией.',
      email_address_not_authorized: 'Этот адрес пока не разрешён для регистрации. Обратитесь к владельцу приложения.',
    })[error.code] || error.message;
  } finally {
    emailBusy = false;
    buttons.forEach(button => { button.disabled = false; });
  }
}
$('email-form').onsubmit = event => { event.preventDefault(); void loginEmail(false); };
$('email-signup').onclick = () => void loginEmail(true);

$('link-github').onclick = async () => {
  const current = view;
  const button = $('link-github');
  button.disabled = true;
  try {
    const linkedUser = await adapter.linkGithub();
    if (current !== view) return;
    showUser(linkedUser);
    $('status').textContent = 'GitHub привязан. Теперь можно входить через GitHub или Google.';
  } catch (error) {
    if (current === view) $('status').textContent = error.message;
  } finally {
    button.disabled = false;
  }
};

$('logout').onclick = async () => {
  try { await adapter.logout(); } catch (error) { $('status').textContent = error.message; }
};
$('refresh').onclick = read;
form.onsubmit = async event => {
  event.preventDefault();
  const values = new FormData(form);
  const row = {name:values.get('name').trim(),major:values.get('major').trim(),gradYear:Number(values.get('gradYear'))};
  if (!row.name || !row.major) { $('data-status').textContent = 'Заполните имя и специальность.'; return; }
  const current = view, button = form.querySelector('button');
  button.disabled = true;
  try {
    await adapter.add(row);
    if (current !== view) return;
    form.reset();
    // В локальном режиме событие storage приходит только в другие вкладки.
    if (demo.checked || mode.value.endsWith('-manual')) await read();
  } catch (error) {
    if (current === view) $('data-status').textContent = error.message;
  } finally { button.disabled = false; }
};
mode.onchange = demo.onchange = () => void connect();
await connect();
try { await finishExternal(); } catch (error) { $('status').textContent = error.message; }
