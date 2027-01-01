// Flickr's small copies: the helpers (image-wizard-flickr.js), and the stages
// that take the originals. Real files throughout; only the network and the
// browser's image decoding are stubbed.
const fs = require( 'fs' );
const path = require( 'path' );
const Module = require( 'module' );
const vue = require( 'vue' );
const DIR = path.join( __dirname, '../../ImageWizard' );

console.warn = () => {};   // lifecycle hooks called outside a component
global.window = global;
global.addEventListener = global.removeEventListener = () => {};
const wiki = {};            // the mw.Api handle, stubbed per test
global.mw = {
	Api: function () { return wiki; },
	config: { get: () => null }, util: { getUrl: ( t ) => '/wiki/' + t }, log: { warn: () => {} }, msg: () => '',
};

const cache = {};
function load( file ) {
	if ( cache[ file ] ) { return cache[ file ].exports; }
	const full = path.join( DIR, file );
	let src = fs.readFileSync( full, 'utf8' );
	if ( /\.vue$/.test( file ) ) { src = src.match( /<script>([\s\S]*)<\/script>/ )[ 1 ]; }
	const m = cache[ file ] = new Module( full, null );
	m.filename = full;
	m.paths = Module._nodeModulePaths( DIR );
	m.require = ( id ) => {
		if ( id === 'vue' ) { return vue; }
		if ( id === '@wikimedia/codex' ) { return new Proxy( {}, { get: () => ( { name: 'stub' } ) } ); }
		if ( /icons\.json$/.test( id ) ) { return new Proxy( {}, { get: () => 'icon' } ); }
		if ( /\.vue$/.test( id ) ) { return { name: id }; }
		return load( id.replace( './', '' ) );
	};
	m._compile( `(function(require, module, exports){${ src }\n})(module.require, module, module.exports)`, full );
	return m.exports;
}
// Stubs go on the api module itself, which every loaded file shares.
const api = load( 'image-wizard-api.js' );
const remote = {}, stashed = [];
Object.assign( api, {
	makeThumbDataUrl: () => Promise.resolve( null ),
	imageSizeOf: ( f ) => Promise.resolve( f.dims || null ),
	fetchRemote: ( url ) => ( remote[ url ] ? Promise.resolve( remote[ url ] ) : Promise.reject( new Error( 'Flickr photo is not under a free licence.' ) ) ),
	stashFile: ( f, ext ) => { stashed.push( f.name || ext ); return Promise.resolve( { filekey: 'key-' + ( f.name || ext ), duplicates: f.dupe || null, duplicateArchive: null } ); },
	stashImageInfo: () => Promise.resolve( { width: 3648, height: 2736, metadata: [ { name: 'GPSImgDirection', value: '90/1' }, { name: 'DateTimeOriginal', value: '2012:03:01 11:39:02' } ] } ),
} );
const flickr = load( 'image-wizard-flickr.js' );

let pass = 0, fail = 0;
function eq( got, want, msg ) {
	if ( JSON.stringify( got ) === JSON.stringify( want ) ) { pass++; return; }
	fail++;
	console.log( `  FAIL: ${ msg }\n    expected: ${ JSON.stringify( want ) }\n    got:      ${ JSON.stringify( got ) }` );
}
function battery( name ) { console.log( '== ' + name ); }
async function settle() { for ( let i = 0; i < 40; i++ ) { await Promise.resolve(); await vue.nextTick(); } }
async function rejects( p ) { try { await p; return null; } catch ( e ) { return e.message; } }
function file( name, w, h, extra ) { return Object.assign( { name, type: 'image/jpeg', size: 4e6, dims: w ? { width: w, height: h } : null }, extra ); }

const PAGE = 'https://www.flickr.com/photos/rollercoasterphilosophy/6822160326/';
const NAME = '6822160326_fda3ba36e4_o.jpg';
function fetched( id, extra ) {
	return { kind: 'item', blob: new Blob( [ 'copy' ], { type: 'image/jpeg' } ), metadata: Object.assign( {
		title: 'Photo ' + id, source: 'Flickr', sourceUrl: 'https://www.flickr.com/photos/someone/' + id + '/', author: 'Jeremy Thompson',
		license: 'cc-by-2.0', cards: [ '{{Flickr|x}}' ], suggestedFileName: id + '.jpg', date: '2012-03-01 11:39:02',
		width: 1024, height: 768, fullWidth: 3648, fullHeight: 2736,
	}, extra ) };
}
const SMALL = { width: 1024, height: 768, fullWidth: 3648, fullHeight: 2736, page: PAGE };

function mount( name, props ) {
	const p = vue.reactive( Object.assign( { files: [], remaining: 200, pendingAlbum: null, embedded: false, incoming: [], incomingUrls: [] }, props ) );
	const events = [];
	const merge = ( ups ) => { const by = new Map( ups.map( ( u ) => [ u.id, u ] ) ); p.files = p.files.map( ( f ) => ( by.has( f.id ) ? Object.assign( {}, f, by.get( f.id ) ) : f ) ); };
	const raw = load( name ).setup( p, { emit: ( e, x ) => {
		events.push( e );
		if ( e === 'add-files' ) { p.files = [ ...p.files, ...x ]; }
		if ( e === 'update' || e === 'patch-files' || e === 'apply' ) { merge( x ); }
		if ( e === 'remove' ) { p.files = p.files.filter( ( f ) => f.id !== x ); }
		if ( e === 'patch' ) { const by = new Map( x.map( ( u ) => [ u.id, u ] ) ); p.photos = p.photos.map( ( f ) => ( by.has( f.id ) ? Object.assign( {}, f, by.get( f.id ) ) : f ) ); }
	} } );
	return { s: vue.proxyRefs( raw ), p, events };
}

( async function () {
	battery( 'a Flickr download is known by its name' );
	eq( [ NAME, '5561030330_84b7dab54f_o.jpg', '6822160326_fda3ba36e4_o (1).jpg', '6822160326_fda3ba36e4_o copy.jpg', '4543899_fda3ba36e4_3k.JPG' ].map( flickr.photoIdOf ),
		[ '6822160326', '5561030330', '6822160326', '6822160326', '4543899' ], 'the names a browser saves, second copies included' );
	eq( [ 'DSC_0001.jpg', 'IMG_20120301_113902.jpg', '12345678_10150123456789_1234567890_o.jpg', '6822160326.jpg', '6822160326_fda3ba36e4_o.txt', '' ].map( flickr.photoIdOf ),
		[ null, null, null, null, null, null ], 'not a camera\'s, not Facebook\'s, not a bare number' );
	eq( [ PAGE, 'http://flickr.com/photos/_/42', 'https://www.flickr.com/people/x', '' ].map( flickr.photoIdIn ), [ '6822160326', '42', null, null ], 'and a page by its link' );

	battery( 'what counts as a small copy' );
	eq( flickr.smallCopyFrom( fetched( '1' ).metadata ).fullWidth, 3648, 'the service names the true size' );
	eq( flickr.smallCopyFrom( { width: 4000, height: 3000 } ), null, 'no true size means we have it' );
	eq( flickr.smallCopyFrom( {} ), null, 'nor does a service that has not been updated yet' );
	eq( flickr.stillSmall( { width: 2048, height: 1536 }, SMALL ).width, 2048, 'a 2048px download is still not the original' );
	eq( flickr.stillSmall( { width: 3648, height: 2736 }, SMALL ), null, 'the original is' );
	eq( [ [ 4, 3 ], [ 3, 4 ], [ 16, 9 ] ].map( ( d ) => flickr.compareShape( { width: d[ 0 ], height: d[ 1 ] }, SMALL ) ), [ 'same', 'turned', 'different' ], 'shapes' );

	battery( 'taking an original' );
	{
		const row = { id: 'a', small: SMALL, exif: { gps: null, date: '2012-03-01', heading: null } };
		const patch = await flickr.takeOriginal( file( NAME, 3648, 2736 ), row );
		eq( [ patch.filekey, patch.stashExt, patch.ownBytes, patch.small.added ], [ 'key-' + NAME, 'jpg', true, true ], 'it replaces the bytes' );
		eq( [ patch.exif.date, patch.exif.heading ], [ '2012-03-01', 90 ], 'Flickr\'s date stays and the camera\'s heading is gained' );
		eq( ( await flickr.takeOriginal( file( NAME, 2736, 3648 ), row ) ).small.turned, true, 'one stored on its side is taken, and marked' );
		eq( await rejects( flickr.takeOriginal( file( NAME, 1024, 768 ), row ) ), 'This file is no bigger than the copy we have.', 'the same copy again' );
		eq( ( await flickr.takeOriginal( file( NAME, 2048, 1536 ), row ) ).small.width, 2048, 'the best a photographer offers is taken too' );
		eq( await rejects( flickr.takeOriginal( file( NAME, 4000, 2000 ), row ) ), 'This file is a different shape, so it may not be the same photo.', 'another photo' );
		eq( await rejects( flickr.takeOriginal( file( NAME, 3648, 2736, { dupe: [ 'Popeye_01.jpg' ] } ), row ) ), 'This photo is already on the wiki as File:Popeye 01.jpg.', 'one already here' );
	}

	battery( 'upload: a dropped download answers its own source' );
	{
		remote[ flickr.photoUrl( '6822160326' ) ] = fetched( '6822160326' );
		const u = mount( 'image-wizard-upload-stage.vue' );
		const p = u.s.onDrop( { dataTransfer: { files: [ file( NAME, 3648, 2736 ), file( 'DSC_0001.jpg', 4000, 3000 ), file( '99999999_aaaaaaaaaa_o.jpg', 4000, 3000 ) ] } } );
		eq( u.p.files.map( ( f ) => f.kind ), [ 'file', 'file', 'file' ], 'all three queue at once' );
		eq( u.s.canContinue, false, 'Continue waits for the lookup' );
		await p; await settle();
		const f = u.p.files[ 0 ];
		eq( [ f.kind, f.ownBytes, f.source.license, f.source.author, f.small ], [ 'url', true, 'cc-by-2.0', 'Jeremy Thompson', null ], 'licence and credit are filled in, at full size' );
		eq( u.p.files.slice( 1 ).map( ( x ) => x.kind ), [ 'file', 'file' ], 'a camera file, and a photo we can\'t use, stay for Source to ask about' );
		eq( u.s.canContinue, true, 'and Continue comes back' );
		stashed.length = 0;
		await u.s.startStash(); await settle();
		eq( stashed.indexOf( NAME ) !== -1, true, 'the uploader\'s own file is what uploads' );
		eq( [ u.p.files[ 0 ].exif.date, u.p.files[ 0 ].exif.heading ], [ '2012-03-01', 90 ], 'with both sets of details' );

		await u.s.onDrop( { dataTransfer: { files: [ file( NAME, 3648, 2736 ) ] } } ); await settle();
		eq( [ u.p.files.length, u.s.rejected.map( ( r ) => r.message ) ], [ 3, [ 'that photo is already in the queue' ] ], 'the same photo twice is refused by name' );
	}
	{
		const u = mount( 'image-wizard-upload-stage.vue' );
		await u.s.onDrop( { dataTransfer: { files: [ file( NAME, 2048, 1536 ) ] } } ); await settle();
		eq( [ u.p.files[ 0 ].small.width, u.p.files[ 0 ].small.fullWidth ], [ 2048, 3648 ], 'a middling download is taken but still marked small' );
	}

	battery( 'upload: a pasted link says its copy is small, and takes the original' );
	{
		remote[ PAGE ] = fetched( '6822160326' );
		const u = mount( 'image-wizard-upload-stage.vue' );
		u.s.urlDraft = PAGE; u.s.submitUrl(); await settle();
		eq( [ u.s.smallCount, u.p.files[ 0 ].small.fullWidth ], [ 1, 3648 ], 'the copy is marked' );
		await u.s.onDrop( { dataTransfer: { files: [ file( NAME, 3648, 2736 ) ] } } ); await settle();
		eq( [ u.p.files.length, u.s.smallCount, u.p.files[ 0 ].ownBytes ], [ 1, 0, true ], 'dropping the original replaces it in the same row' );
		stashed.length = 0;
		await u.s.startStash(); await settle();
		eq( stashed, [ NAME ], 'and only the original uploads' );
	}
	{
		remote[ PAGE ] = Object.assign( fetched( '6822160326', { imageRefused: true, width: null, height: null, fullWidth: null, fullHeight: null } ), { blob: new Blob( [] ) } );
		const u = mount( 'image-wizard-upload-stage.vue' );
		u.s.urlDraft = PAGE; u.s.submitUrl(); await settle();
		eq( [ u.p.files.length, u.s.urlError ], [ 0, 'Flickr won’t send us this photo. Download it from Flickr, then drop the file here. We’ll fill in its licence and credit.' ], 'if Flickr stops sending copies, the reader is told what to do' );
		remote[ flickr.photoUrl( '6822160326' ) ] = remote[ PAGE ];
		await u.s.onDrop( { dataTransfer: { files: [ file( NAME, 3648, 2736 ) ] } } ); await settle();
		eq( [ u.p.files[ 0 ].kind, u.p.files[ 0 ].source.license ], [ 'url', 'cc-by-2.0' ], 'and doing it works' );
		remote[ PAGE ] = remote[ flickr.photoUrl( '6822160326' ) ] = fetched( '6822160326' );
	}

	battery( 'upload: a pasted video link' );
	for ( const embedded of [ false, true ] ) {
		const V = 'https://www.youtube.com/watch?v=5FD5DlFpvhM';
		remote[ V ] = { kind: 'item', blob: new Blob( [] ), metadata: { source: 'YouTube (CC BY)', license: 'cc-by-3.0', sourceUrl: V, imageRefused: true, cards: [] } };
		const u = mount( 'image-wizard-upload-stage.vue', { embedded: embedded } );
		u.s.urlDraft = V; u.s.submitUrl(); await settle();
		eq( [ u.p.files.length, u.s.urlError ], [ 0, 'We can’t take an image from a video for you. Save the part you want as a screenshot, then ' +
			( embedded ? 'close this and upload the file.' : 'drop the file here. We’ll ask for this link on the next step.' ) ], 'says how to use a still instead' );
	}

	battery( 'upload, in place: a download dropped on an article' );
	{
		const u = mount( 'image-wizard-upload-stage.vue', { embedded: true } );
		await u.s.onDrop( { dataTransfer: { files: [ file( NAME, 3648, 2736 ) ] } } );
		await u.s.startStash(); await settle();
		eq( [ u.p.files[ 0 ].kind, u.events.filter( ( e ) => e === 'continue' ).length ], [ 'url', 1 ], 'passes straight through with its source answered' );
	}

	battery( 'the originals panel' );
	{
		const rows = [ '1111', '2222', '3333' ].map( ( n ) => ( { id: n, name: n, small: Object.assign( {}, SMALL, { page: 'https://www.flickr.com/photos/x/' + n } ), exif: null } ) );
		const o = mount( 'image-wizard-originals.vue', { photos: rows } );
		eq( o.s.noteFor( o.p.photos[ 0 ] ).text, 'We have 1024 × 768. The original is 3648 × 2736.', 'each row says what is missing' );
		await o.s.addFiles( [ file( '2222_aaaaaaaaaa_o.jpg', 3648, 2736 ), file( '1111_aaaaaaaaaa_o.jpg', 3648, 2736 ), file( 'holiday.jpg', 3648, 2736 ), file( '4444_aaaaaaaaaa_o.jpg', 3648, 2736 ) ] );
		eq( o.p.photos.map( ( r ) => !!r.small.added ), [ true, true, false ], 'a pile sorts itself out by id' );
		eq( o.p.photos[ 0 ].filekey, 'key-1111_aaaaaaaaaa_o.jpg', 'each to its own photo' );
		eq( o.s.strays.map( ( x ) => x.name ), [ 'holiday.jpg', '4444_aaaaaaaaaa_o.jpg' ], 'and the rest are named' );
		eq( o.events.filter( ( e ) => e === 'busy' ).length, 2, 'Continue is held, then let go' );
		o.s.oneInput = { click: () => {} };
		o.s.chooseFor( o.p.photos[ 2 ] );
		await o.s.onPickOne( { target: { files: [ file( 'renamed.jpg', 1000, 750 ) ], value: '' } } );
		eq( o.s.noteFor( o.p.photos[ 2 ] ), { text: 'This file is no bigger than the copy we have.', error: true }, 'a wrong file says why on its row' );
		await o.s.onPickOne( { target: { files: [], value: '' } } );
		o.s.chooseFor( o.p.photos[ 2 ] );
		await o.s.onPickOne( { target: { files: [ file( 'renamed.jpg', 3648, 2736 ) ], value: '' } } );
		eq( o.s.noteFor( o.p.photos[ 2 ] ).text, 'Full size added, 3648 × 2736.', 'a renamed download goes in by its row' );
		eq( o.s.noteFor( { id: 'z', small: Object.assign( {}, SMALL, { width: 2048, height: 1536, added: true } ) } ).text, 'Added at 2048 × 1536. The original is 3648 × 2736.', 'and one short of the original says so' );
	}

	battery( 'main: small copies stop at Source, and originals survive Back' );
	{
		const m = mount( 'image-wizard-main.vue', { mode: 'full', initialFiles: [], initialUrls: [], presetSubject: null, locations: null } ).s;
		m.addFiles( [ { id: 'a', kind: 'url', source: { url: PAGE }, small: null } ] );
		m.goFromUpload();
		eq( m.stage, 'subject', 'a full-size linked photo skips Source as before' );
		m.goBack(); m.reset();
		m.addFiles( [ { id: 'a', kind: 'url', source: { url: PAGE }, small: SMALL } ] );
		m.goFromUpload();
		eq( m.stage, 'source', 'a small one stops there' );

		m.reset();
		const kept = [ { name: 'p', filekey: 'copy', stashExt: 'jpg', sourceUrl: PAGE, source: { url: PAGE }, small: SMALL } ];
		m.addAlbum( { url: 'x', candidates: [] } ); m.push( 'cull' ); m.confirmCull( kept );
		eq( m.stage, 'source', 'so does an album\'s' );
		m.patchFiles( [ { id: m.files[ 0 ].id, filekey: 'original', ownBytes: true, small: Object.assign( {}, SMALL, { added: true } ) } ] );
		m.goBack(); m.confirmCull( kept );
		eq( [ m.files.length, m.files[ 0 ].filekey, m.files[ 0 ].small.added ], [ 1, 'original', true ], 'Back onto Cull doesn\'t bring the small copy back' );

		m.reset();
		m.addFiles( [ { id: 'a', kind: 'url', ownBytes: true, source: { url: PAGE } } ] );
		m.addAlbum( { url: 'x', candidates: [] } ); m.push( 'cull' ); m.confirmCull( kept );
		eq( m.files.map( ( f ) => f.id ), [ 'a' ], 'an album photo whose original is already queued isn\'t added again' );
	}

	battery( 'source: a hand-picked file with a Flickr link' );
	{
		const at = async ( w, h ) => {
			const s = mount( 'image-wizard-source-stage.vue', { files: [ { id: 'p', kind: 'file', name: 'a.jpg', filekey: 'OWN', size: { width: w, height: h }, exif: null } ] } );
			remote[ PAGE ].blob.dims = { width: 1024, height: 768 };
			s.s.onBatchUpdate( { branch: 'found', foundMode: 'known', sourceId: 'flickr' } );
			s.s.onPhotoUpdate( 'p', { url: PAGE } );
			await new Promise( ( r ) => setTimeout( r, 560 ) ); await settle();
			return s;
		};
		const full = await at( 3648, 2736 );
		eq( [ full.p.files[ 0 ].filekey, full.p.files[ 0 ].small, full.s.canContinue ], [ 'OWN', undefined, true ], 'the original is left alone' );
		const mid = await at( 2048, 1536 );
		eq( [ mid.p.files[ 0 ].filekey, mid.p.files[ 0 ].small.width, mid.s.originalNote( 'p' ) ], [ 'OWN', 2048, null ], 'a better copy than Flickr\'s is kept, but listed as small' );
		const tiny = await at( 640, 480 );
		eq( [ tiny.p.files[ 0 ].filekey, tiny.p.files[ 0 ].small.width ], [ 'key-jpg', 1024 ], 'a worse one is swapped for Flickr\'s' );
		eq( tiny.s.originalNote( 'p' ).text, 'We’ll upload the copy Flickr sent us (1024 × 768) instead of yours (640 × 480).', 'and not called full size' );
		tiny.s.onOriginalAction( 'p', 'keep' ); await settle();
		eq( [ tiny.p.files[ 0 ].filekey, tiny.p.files[ 0 ].small.width ], [ 'OWN', 640 ], 'unless they keep theirs' );
		tiny.s.onPhotoUpdate( 'p', { url: '' } ); await settle();
		eq( tiny.p.files[ 0 ].small, null, 'clearing the link takes it off the list' );
	}

	battery( 'replacing files already on the wiki' );
	{
		const pages = {
			'File:Small.jpg': { w: 1024, h: 768, text: '{{Flickr|' + PAGE + '}}' },
			'File:Done.jpg': { w: 4080, h: 3072, text: '{{Flickr|https://www.flickr.com/photos/x/2222/}}' },
			'File:Other.jpg': { w: 800, h: 600, text: '{{Own}}' },
			'File:Tiny.jpg': { w: 884, h: 663, text: '{{Flickr|https://www.flickr.com/photos/x/5555/}}' },
			'File:Eight.jpg': { w: 800, h: 533, text: '{{Flickr|https://www.flickr.com/photos/x/7777/}}' },
			'File:Camera.jpg': { w: 1024, h: 683, text: '{{Flickr|https://www.flickr.com/photos/x/8888/}}', meta: [ { name: 'Model', value: 'X' } ] },
			'File:Old.jpg': { w: 1024, h: 683, text: '{{Flickr|https://www.flickr.com/photos/x/6666/}}', meta: [ { name: 'Orientation', value: 1 } ] },
			'File:Second.jpg': { w: 768, h: 1024, text: '{{Flickr|https://www.flickr.com/photos/x/3333/}}' },
		};
		const posts = [];
		wiki.get = ( q ) => Promise.resolve( q.list ? { query: { allimages: Object.keys( pages ).map( ( t ) => ( { title: t, width: pages[ t ].w, height: pages[ t ].h, url: t } ) ) } } :
			{ query: { pages: [ { title: q.titles, imageinfo: [ { width: pages[ q.titles ].w, height: pages[ q.titles ].h } ] } ] } } );
		wiki.post = ( q ) => Promise.resolve( { query: { pages: q.titles.split( '|' ).map( ( t ) => ( { title: t, imageinfo: [ { thumburl: t, metadata: pages[ t ].meta || null } ], revisions: [ { slots: { main: { content: pages[ t ].text } } } ] } ) ) } } );
		wiki.postWithEditToken = ( q ) => { posts.push( q ); return Promise.resolve( { upload: { result: 'Success' } } ); };
		const r = mount( 'image-wizard-replace.vue' ).s;
		await r.load();
		eq( r.rows.map( ( x ) => x.title ), [ 'File:Second.jpg', 'File:Old.jpg', 'File:Small.jpg' ], 'only Flickr\'s 1024px copies, newest first: not smaller files, nor any with camera details' );
		pages[ 'File:Second.jpg' ].w = 3072; pages[ 'File:Second.jpg' ].h = 4080;   // someone else got there first
		await r.addFiles( [ file( NAME, 3648, 2736 ), file( '3333_aaaaaaaaaa_o.jpg', 3072, 4080 ), file( '6666_aaaaaaaaaa_o.jpg', 1024, 683 ), file( 'x.jpg', 10, 10 ) ] ); await settle();
		eq( posts.map( ( p ) => [ p.action, p.filename, p.filekey, p.comment, p.assert ] ),
			[ [ 'upload', 'Small.jpg', 'key-' + NAME, 'Full-size original from Flickr', 'user' ] ], 'each goes up as a new version of its own file, once' );
		eq( r.rows.map( ( x ) => r.noteFor( x ) ), [ 'Someone has already replaced this, 3072 × 4080.', 'This is already the original, 1024 × 683.', 'Replaced, 3648 × 2736.' ], 'the rows say so' );
		eq( [ r.left, r.doneCount, r.batch.total, r.problems.length ], [ 0, 1, 0, 1 ], 'and the counts agree' );
	}
	{
		wiki.postWithEditToken = () => Promise.reject( new Error( 'x' ) );
		wiki.get = ( q ) => Promise.resolve( q.list ? { query: { allimages: [ { title: 'File:Small.jpg', width: 1024, height: 768 } ] } } : { query: { pages: [ { title: q.titles, missing: true } ] } } );
		wiki.post = () => Promise.resolve( { query: { pages: [ { title: 'File:Small.jpg', revisions: [ { slots: { main: { content: PAGE } } } ] } ] } } );
		const r = mount( 'image-wizard-replace.vue' ).s;
		await r.load();
		await r.addFiles( [ file( NAME, 3648, 2736 ) ] ); await settle();
		eq( [ r.rows[ 0 ].state, r.noteFor( r.rows[ 0 ] ), r.left ], [ 'error', 'This file is no longer on the wiki.', 1 ], 'a failure is named and can be tried again' );
	}

	battery( 'a Flickr photo that is already on the wiki' );
	{
		const LINKS = [
			[ 'https://www.flickr.com/photos/rollercoasterphilosophy/7001/', 'File:Old name.jpg' ],
			[ 'http://www.flickr.com/photos/32916425@N04/7001', 'File:Old number.jpg' ],
			[ 'https://www.flickr.com/photos/rollercoasterphilosophy/70015/', 'File:Longer id.jpg' ],
		];
		const asked = [];
		wiki.get = ( q ) => {
			asked.push( q.euquery );
			return Promise.resolve( { query: { exturlusage: LINKS.filter( ( l ) => l[ 0 ].replace( /^https?:\/\//, '' ).indexOf( q.euquery ) === 0 ).map( ( l ) => ( { url: l[ 0 ], title: l[ 1 ] } ) ) } } );
		};
		const meta = { sourceUrl: 'https://www.flickr.com/photos/rollercoasterphilosophy/7001/', sourceUrlAlias: 'https://www.flickr.com/photos/32916425%40N04/7001/' };
		eq( await flickr.filesShowing( meta ), [ 'Old name.jpg', 'Old number.jpg' ], 'found under either address, and a longer id is not a match' );
		await flickr.filesShowing( meta );
		eq( asked, [ 'www.flickr.com/photos/rollercoasterphilosophy/7001', 'www.flickr.com/photos/32916425@N04/7001' ], 'asked once for each address, then remembered' );
		eq( await flickr.filesShowing( { sourceUrl: 'https://commons.wikimedia.org/wiki/File:X.jpg' } ), [], 'other sources aren\'t asked about' );
		wiki.get = () => Promise.reject( new Error( 'down' ) );
		eq( await flickr.filesShowing( { sourceUrl: 'https://www.flickr.com/photos/x/7002/' } ), [], 'a failed lookup costs a warning, not the photo' );

		wiki.get = ( q ) => Promise.resolve( { query: { exturlusage: /800[13]$/.test( q.euquery ) ? [ { url: 'https://' + q.euquery, title: 'File:Here.jpg' } ] : [] } } );
		const link = ( n ) => 'https://www.flickr.com/photos/someone/' + n + '/';
		[ '8001', '8002', '8003' ].forEach( ( n ) => { remote[ link( n ) ] = remote[ flickr.photoUrl( n ) ] = fetched( n ); } );

		const u = mount( 'image-wizard-upload-stage.vue' );
		u.s.urlDraft = link( '8001' ); u.s.submitUrl(); await settle();
		u.s.urlDraft = link( '8002' ); u.s.submitUrl(); await settle();
		eq( [ u.p.files.length, u.s.onWikiFiles.map( ( f ) => f.onWiki ) ], [ 2, [ [ 'Here.jpg' ] ] ], 'upload: a pasted link is queued, and named as already here' );
		eq( u.s.canContinue, true, 'which doesn\'t stop it' );
		await u.s.onDrop( { dataTransfer: { files: [ file( '8003_aaaaaaaaaa_o.jpg', 3648, 2736 ) ] } } ); await settle();
		eq( u.s.onWikiFiles.length, 2, 'so is a dropped download' );
		u.s.onWikiFiles.slice().forEach( ( f ) => u.s.removeOne( f.id ) );
		eq( [ u.p.files.length, u.s.onWikiFiles.length ], [ 1, 0 ], 'and removing them clears the message' );

		const e = mount( 'image-wizard-upload-stage.vue', { embedded: true } );
		await e.s.addRemoteUrls( [ link( '8001' ) ] ); await e.s.startStash(); await settle();
		eq( [ e.events.indexOf( 'continue' ), e.s.reviewing, e.s.canProceed ], [ -1, true, true ], 'in place, the run stops to say so, with Continue ready' );
		e.s.proceedFromReview();
		eq( e.events.indexOf( 'continue' ) !== -1, true, 'and goes on when told to' );

		const c = mount( 'image-wizard-cull-stage.vue', { candidates: [ '8001', '8002', '8003' ].map( ( n ) => ( { url: link( n ), title: n } ) ), dropped: [] } );
		c.s.selectAll(); c.s.startStash(); await settle(); await settle();
		eq( [ c.s.keptCount, c.s.repeats.map( ( r ) => r.candidate.title ) ], [ 3, [ '8001', '8003' ] ], 'cull: an album says which are here' );
		c.s.leaveOut( c.s.repeats );
		eq( [ c.s.keptCount, c.s.repeats.length, Array.from( c.s.selected ) ], [ 1, 0, [ 1 ] ], 'and leaves them out, here and on the grid' );

		const s = mount( 'image-wizard-source-stage.vue', { files: [ { id: 'p', kind: 'file', name: 'a.jpg', filekey: 'OWN', size: { width: 3648, height: 2736 }, exif: null } ] } );
		s.s.onBatchUpdate( { branch: 'found', foundMode: 'known', sourceId: 'flickr' } );
		s.s.onPhotoUpdate( 'p', { url: link( '8001' ) } );
		await new Promise( ( r ) => setTimeout( r, 560 ) ); await settle();
		eq( [ s.s.onWikiFor( 'p' ), s.s.canContinue ], [ [ 'Here.jpg' ], true ], 'source: a link typed by hand says so too' );
		s.s.onPhotoUpdate( 'p', { url: link( '8002' ) } );
		eq( s.s.onWikiFor( 'p' ), [], 'until the link changes' );
	}

	console.log( `\n${ pass } passed, ${ fail } failed` );
	process.exit( fail ? 1 : 0 );
}() );
