import 'package:idb_shim/idb.dart';

import 'file_store_factory_stub.dart'
    if (dart.library.js_interop) 'file_store_factory_web.dart'
    as impl;

/// IndexedDB du navigateur ; en mémoire pour les tests sur la VM.
IdbFactory newFileStoreFactory() => impl.newFileStoreFactory();
