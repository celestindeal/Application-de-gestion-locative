// Lecture du texte d'un ticket (photo) ou d'une facture (PDF), sur l'appareil.
// Le document n'est envoyé nulle part. Les outils libres (Tesseract, PDF.js)
// sont téléchargés à la première lecture ; leur version est figée et leur
// contenu contrôlé par empreinte : un fichier modifié est refusé.
(() => {
  const cdn = 'https://cdn.jsdelivr.net/npm/';
  const files = {
    tesseract: [
      'tesseract.js@5.1.1/dist/tesseract.min.js',
      'qOKZGNCYsrBuEBK9rv+0rsBEXF1WVHCQI+C9H0QqgOg=',
    ],
    worker: [
      'tesseract.js@5.1.1/dist/worker.min.js',
      'rKEiljn8mQfYb5boJZVaK3xXFtF/O8Os1x+cerZhgfw=',
    ],
    core: [
      'tesseract.js-core@5.1.1/tesseract-core-lstm.wasm.js',
      'jwSqDMgee94z+A6S+gGnpmXwtIhNCYrPXenHEEoR36o=',
    ],
    coreSimd: [
      'tesseract.js-core@5.1.1/tesseract-core-simd-lstm.wasm.js',
      'ziDtqVM8vtHmwrQnb7rh4K3GG2dUtVEwhL5gF4e0V88=',
    ],
    french: [
      '@tesseract.js-data/fra@1.0.0/4.0.0_best_int/fra.traineddata.gz',
      '1hETlnKzdSxwl+Zx5KHZIJ39N/KusIHvZIf7ozUeklU=',
    ],
    pdf: [
      'pdfjs-dist@4.10.38/legacy/build/pdf.min.mjs',
      'ROxvARAn7nd5E4a2bBSHal/CniC/BDPAfGcm//chK3I=',
    ],
    pdfWorker: [
      'pdfjs-dist@4.10.38/legacy/build/pdf.worker.min.mjs',
      'vYiAUXiibHKduMAQeltjDLkA7AcPTYx1KaPkVTCv1B0=',
    ],
  };

  async function bytesOf(name) {
    const [path, hash] = files[name];
    const r = await fetch(cdn + path, {
      integrity: 'sha256-' + hash,
      credentials: 'omit',
      referrerPolicy: 'no-referrer',
    });
    if (!r.ok) throw new Error('outil de lecture indisponible');
    return r.arrayBuffer();
  }

  async function scriptUrl(name) {
    return URL.createObjectURL(
      new Blob([await bytesOf(name)], { type: 'text/javascript' }),
    );
  }

  // Instructions SIMD : plus rapide, absentes des vieux appareils.
  const simd = () =>
    WebAssembly.validate(
      new Uint8Array([
        0, 97, 115, 109, 1, 0, 0, 0, 1, 5, 1, 96, 0, 1, 123, 3, 2, 1, 0, 10,
        10, 1, 8, 0, 65, 0, 253, 15, 253, 98, 11,
      ]),
    );

  let ocr;
  async function startOcr() {
    const [main, worker, core, french] = await Promise.all([
      scriptUrl('tesseract'),
      scriptUrl('worker'),
      scriptUrl(simd() ? 'coreSimd' : 'core'),
      bytesOf('french').then((b) => URL.createObjectURL(new Blob([b]))),
    ]);
    await new Promise((ok, ko) => {
      const s = document.createElement('script');
      s.src = main;
      s.onload = ok;
      s.onerror = () => ko(new Error('outil de lecture indisponible'));
      document.head.append(s);
    });
    return new Promise((ok, ko) =>
      window.Tesseract.createWorker('fra', 1, {
        workerPath: worker,
        workerBlobURL: false,
        // Tesseract attend une adresse qui finit par « js » et complète celle
        // de la langue : la suite du « # » est ignorée au chargement.
        corePath: core + '#core.js',
        langPath: french + '#',
        cacheMethod: 'none',
        // Sans cela, un démarrage raté attend sans fin.
        errorHandler: (e) => ko(new Error(String(e))),
      }).then(ok, ko),
    );
  }

  // Réduit une photo de téléphone : plus rapide, et à l'endroit.
  async function photo(blob) {
    const image = await createImageBitmap(blob, {
      imageOrientation: 'from-image',
    });
    const scale = Math.min(1, 2400 / Math.max(image.width, image.height));
    const canvas = document.createElement('canvas');
    canvas.width = Math.round(image.width * scale);
    canvas.height = Math.round(image.height * scale);
    canvas.getContext('2d').drawImage(image, 0, 0, canvas.width, canvas.height);
    image.close();
    return canvas;
  }

  async function recognize(canvas) {
    ocr ??= startOcr();
    let worker;
    try {
      worker = await ocr;
    } catch (e) {
      ocr = undefined;
      throw e;
    }
    return (await worker.recognize(canvas)).data.text;
  }

  let pdfjs;
  async function startPdf() {
    const [main, worker] = await Promise.all([
      scriptUrl('pdf'),
      scriptUrl('pdfWorker'),
    ]);
    const lib = await import(main);
    lib.GlobalWorkerOptions.workerSrc = worker;
    return lib;
  }

  async function readPdf(bytes) {
    pdfjs ??= startPdf();
    let lib;
    try {
      lib = await pdfjs;
    } catch (e) {
      pdfjs = undefined;
      throw e;
    }
    const doc = await lib.getDocument({ data: bytes, isEvalSupported: false })
      .promise;
    try {
      const pages = Math.min(doc.numPages, 3);
      let text = '';
      for (let n = 1; n <= pages; n++) {
        const content = await (await doc.getPage(n)).getTextContent();
        // Même hauteur, même ligne : un montant suit ainsi son libellé.
        const rows = new Map();
        for (const i of content.items) {
          if (!i.str?.trim()) continue;
          const y = Math.round(i.transform[5] / 3);
          const key = rows.has(y) ? y : rows.has(y - 1) ? y - 1 : y;
          if (!rows.has(key)) rows.set(key, []);
          rows.get(key).push([i.transform[4], i.str]);
        }
        for (const y of [...rows.keys()].sort((a, b) => b - a)) {
          text +=
            rows
              .get(y)
              .sort((a, b) => a[0] - b[0])
              .map((x) => x[1])
              .join(' ') + '\n';
        }
      }
      if (text.replace(/\s/g, '').length > 30) return text;
      // PDF scanné : il ne contient qu'une image.
      text = '';
      for (let n = 1; n <= pages; n++) {
        const page = await doc.getPage(n);
        const viewport = page.getViewport({ scale: 2 });
        const canvas = document.createElement('canvas');
        canvas.width = viewport.width;
        canvas.height = viewport.height;
        await page.render({ canvasContext: canvas.getContext('2d'), viewport })
          .promise;
        text += (await recognize(canvas)) + '\n';
      }
      return text;
    } finally {
      doc.destroy();
    }
  }

  window.lireDocument = async (bytes, type) =>
    type === 'application/pdf'
      ? readPdf(bytes)
      : recognize(await photo(new Blob([bytes], { type })));
})();
