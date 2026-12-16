function listingPhoto(form) {
const picker = document.getElementById('business-picture');
const preview = document.getElementById('photo-preview');
const removePhoto = document.getElementById('remove-photo');
const photoStatus = document.getElementById('photo-status');
const submitRegistration = form.querySelector('[type=submit]');
let photoVersion = 0, photoData = null;
// Some phone browsers include EXIF or comments even after canvas export.
// Remove optional metadata from our own JPEG before sending it for validation.
function listingJpeg(encoded) {
  const bytes=atob(encoded);
  if (!bytes.startsWith('\xff\xd8')) throw Error();
  let out=bytes.slice(0,2), pos=2;
  while(pos+4<=bytes.length) {
    if(bytes.charCodeAt(pos)!==255) throw Error();
    const marker=bytes.charCodeAt(pos+1);
    if(marker===218) return btoa(out+bytes.slice(pos));
    const length=bytes.charCodeAt(pos+2)*256+bytes.charCodeAt(pos+3);
    const next=pos+2+length;
    if(length<2 || next>bytes.length) throw Error();
    if(!(marker>=224 && marker<=239) && marker!==254) out+=bytes.slice(pos,next);
    pos=next;
  }
  throw Error();
}
function clearPhoto() {
  photoVersion++;
  picker.value = '';
  photoData = null;
  preview.hidden = removePhoto.hidden = true;
  preview.removeAttribute('src');
  photoStatus.textContent = '';
  submitRegistration.disabled = false;
}
removePhoto.onclick = clearPhoto;
form.addEventListener('reset', clearPhoto);
picker.addEventListener('change', async () => {
  const file = picker.files[0];
  if (!file) return clearPhoto();
  const version = ++photoVersion;
  photoData = null;
  submitRegistration.disabled = true;
  preview.hidden = true;
  removePhoto.hidden = false;
  photoStatus.textContent = 'Preparing your photo…';
  let source;
  let problem = "This photo could not be opened. Try a JPG or PNG, or choose a cropped screenshot of the photo.";
  try {
    if (file.size > 20*1024*1024) {
      problem='This photo is over 20 MB. Choose a smaller photo or a cropped screenshot.';
      throw Error();
    }
    const prefix=file.slice(0,32);
    const header = new Uint8Array(await (prefix.arrayBuffer ? prefix.arrayBuffer() : new Response(prefix).arrayBuffer()));
    const signature = String.fromCharCode(...header);
    const phoneFormat=signature.slice(4,8)==='ftyp' &&
      /^(heic|heix|hevc|hevx|mif1|msf1|avif|avis)$/.test(signature.slice(8,12));
    if (!(signature.startsWith('\xff\xd8\xff') || signature.startsWith('\x89PNG\r\n\x1a\n') ||
        (signature.startsWith('RIFF') && signature.slice(8,12)==='WEBP') || phoneFormat)) throw Error();
    if (phoneFormat) problem='Your browser could not open this phone photo. Save it as a JPG or use a cropped screenshot.';
    // Phone and messaging apps can give WebP content a .jpg filename.
    const type = signature.startsWith('RIFF') ? 'image/webp' :
      signature.startsWith('\x89PNG') ? 'image/png' :
      !phoneFormat ? 'image/jpeg' :
      /^avi/.test(signature.slice(8,12)) ? 'image/avif' : 'image/heic';
    source = URL.createObjectURL(file.slice(0,file.size,type));
    const image = new Image();
    await new Promise((resolve,reject)=>{
      image.onload=resolve;
      image.onerror=reject;
      image.src=source;
    });
    if (version !== photoVersion) return;
    problem='This photo is too large to resize here. Try a smaller photo or a cropped screenshot.';
    if (!image.naturalWidth || image.naturalWidth*image.naturalHeight > 64000000) throw Error();
    const canvas = document.createElement('canvas');
    for (const [size,quality] of [[960,.82],[800,.75],[640,.68],[480,.60],[360,.55],[256,.48]]) {
      const scale = Math.min(1,size/Math.max(image.naturalWidth,image.naturalHeight));
      canvas.width = Math.max(1,Math.round(image.naturalWidth*scale));
      canvas.height = Math.max(1,Math.round(image.naturalHeight*scale));
      const ctx = canvas.getContext('2d');
      ctx.fillStyle = '#fff';
      ctx.fillRect(0,0,canvas.width,canvas.height);
      ctx.drawImage(image,0,0,canvas.width,canvas.height);
      const jpeg = canvas.toDataURL('image/jpeg',quality);
      if (!jpeg.startsWith('data:image/jpeg;base64,')) continue;
      const encoded=listingJpeg(jpeg.slice(23));
      if (encoded.length <= 131072) {
        photoData = encoded;
        preview.src = 'data:image/jpeg;base64,'+encoded;
        preview.hidden = false;
        photoStatus.textContent = 'Photo ready · '+canvas.width+' × '+canvas.height+' · '+Math.ceil(photoData.length*0.75/1024)+' KB';
        submitRegistration.disabled = false;
        return;
      }
    }
    throw Error();
  } catch {
    if (version === photoVersion) {
      picker.value = '';
      photoStatus.textContent = problem+' To continue without a photo, press Remove photo.';
    }
  } finally {
    if (source) URL.revokeObjectURL(source);
  }
});

return {get data(){return photoData},clear:clearPhoto};
}
