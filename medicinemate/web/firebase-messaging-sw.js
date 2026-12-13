importScripts(
  'https://www.gstatic.com/firebasejs/11.0.2/firebase-app-compat.js',
);
importScripts(
  'https://www.gstatic.com/firebasejs/11.0.2/firebase-messaging-compat.js',
);

firebase.initializeApp({
  apiKey: 'AIzaSyA0Am4IuyNJcnbm1muL9rvR32CsDU3cIpk',
  appId: '1:573890247005:web:f8f16498d33b7a7f2310b4',
  authDomain: 'medicine-mate.firebaseapp.com',
  messagingSenderId: '573890247005',
  projectId: 'medicine-mate',
  storageBucket: 'medicine-mate.firebasestorage.app',
});

firebase.messaging();
