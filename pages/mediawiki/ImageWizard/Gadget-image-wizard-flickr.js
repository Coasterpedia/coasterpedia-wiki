/**
 * image-wizard-flickr.js
 *
 * Since December 2026 Flickr sends everyone but a photo's owner a copy of at
 * most 1024px, free licence or not, and has told us it won't make an exception.
 * The original has to be downloaded by hand from its page. What this file does
 * is make that cheap: a Flickr download is named `<photo id>_<secret>_o.jpg`, so
 * a pile of them can be matched to their photos without asking anyone which is
 * which.
 *
 * Never fetch the original some other way (a signed URL, a session cookie): the
 * limit is deliberate.
 *
 * A record whose bytes are smaller than the photo at its source carries
 *   small: { width, height, fullWidth, fullHeight, page, added? }
 * and `added` once the original has replaced them.
 */

const api = require( './image-wizard-api.js' );
const mwApi = new mw.Api();

// The id, a ten-digit hex secret and a size letter, then whatever the browser or
// Finder adds to a second copy.
const DOWNLOAD_NAME = /^(\d{4,12})_[0-9a-f]{10}_[a-z0-9]{1,2}(?:_d)?(?:[ -]?\(\d+\)| copy(?: \d+)?)?\.(?:jpe?g|png|gif|tiff?)$/i;

function photoIdOf( filename ) {
	const m = DOWNLOAD_NAME.exec( String( filename || '' ).trim() );
	return m ? m[ 1 ] : null;
}
function photoIdIn( url ) {
	const m = /flickr\.com\/photos\/[^/\s|}]+\/(\d+)/i.exec( String( url || '' ) );
	return m ? m[ 1 ] : null;
}
// Flickr ignores the member's name here, and so does /imagefetch.
function photoUrl( id ) { return 'https://www.flickr.com/photos/_/' + id; }

function long( size ) { return Math.max( size.width, size.height ); }

// The `small` for a fetched photo, or null when we were sent all of it.
function smallCopyFrom( metadata ) {
	const m = metadata || {};
	if ( !m.fullWidth || !m.fullHeight || !m.width || !m.height ) { return null; }
	return { width: m.width, height: m.height, fullWidth: m.fullWidth, fullHeight: m.fullHeight, page: m.sourceUrl || '' };
}
// The `small` for a file of this size, given what we know of the photo. Null
// once it is the original, or as good as.
function stillSmall( size, small ) {
	if ( !small || !size || long( size ) >= Math.max( small.fullWidth, small.fullHeight ) * 0.95 ) { return null; }
	return Object.assign( {}, small, { width: size.width, height: size.height } );
}
// Flickr described the photo but sent no picture at all.
function wasRefused( result ) {
	return !!( result && result.kind === 'item' && result.metadata && result.metadata.imageRefused );
}
function isSmall( photo ) { return !!( photo.small && !photo.small.added ); }

// 'same', 'turned' (one is on its side) or 'different'.
function compareShape( a, b ) {
	const near = ( x, y ) => Math.abs( x - y ) / y <= 0.02;
	const ra = a.width / a.height, rb = b.width / b.height;
	if ( near( ra, rb ) ) { return 'same'; }
	return near( ra, 1 / rb ) ? 'turned' : 'different';
}

/* Whether two files are the same picture at different sizes. Only asked of a
 * file whose NAME looks like a Flickr download, to catch one that isn't. */
const PRINT_SIDE = 24;
async function fingerprint( blob ) {
	const bmp = await createImageBitmap( blob, { resizeWidth: 96, resizeQuality: 'medium' } );
	try {
		const canvas = document.createElement( 'canvas' );
		canvas.width = canvas.height = PRINT_SIDE;
		const ctx = canvas.getContext( '2d' );
		ctx.imageSmoothingQuality = 'high';
		ctx.drawImage( bmp, 0, 0, PRINT_SIDE, PRINT_SIDE );
		const d = ctx.getImageData( 0, 0, PRINT_SIDE, PRINT_SIDE ).data;
		const grey = [];
		for ( let i = 0; i < d.length; i += 4 ) { grey.push( 0.3 * d[ i ] + 0.59 * d[ i + 1 ] + 0.11 * d[ i + 2 ] ); }
		return grey;
	} finally {
		if ( bmp.close ) { bmp.close(); }
	}
}
function quarterTurn( p ) {
	return p.map( function ( _, i ) {
		const x = i % PRINT_SIDE, y = Math.floor( i / PRINT_SIDE );
		return p[ ( PRINT_SIDE - 1 - x ) * PRINT_SIDE + y ];
	} );
}
function correlation( a, b ) {
	const mean = ( p ) => p.reduce( ( s, v ) => s + v, 0 ) / p.length;
	const ma = mean( a ), mb = mean( b );
	let ab = 0, aa = 0, bb = 0;
	a.forEach( function ( v, i ) {
		ab += ( v - ma ) * ( b[ i ] - mb );
		aa += ( v - ma ) * ( v - ma );
		bb += ( b[ i ] - mb ) * ( b[ i ] - mb );
	} );
	return aa && bb ? ab / Math.sqrt( aa * bb ) : 0;
}
// True, false, or null when the browser can't read one of them (a TIFF, say).
// Any quarter turn counts: Flickr turns its copies but not the original.
async function samePicture( a, b ) {
	let pa, pb;
	try {
		pa = await fingerprint( a );
		pb = await fingerprint( b );
	} catch ( e ) { return null; }
	for ( let turn = 0; turn < 4; turn++ ) {
		if ( correlation( pa, pb ) > 0.9 ) { return true; }
		pb = quarterTurn( pb );
	}
	return false;
}

function refuse( message ) { return Promise.reject( new Error( message ) ); }

// Checks shared by a photo in the batch and one already on the wiki. Resolves to
// { size, shape }; `held` is the size being replaced.
async function checkOriginal( file, held ) {
	const bad = api.validateUpload( { name: file.name, size: file.size, type: file.type } );
	if ( bad ) { return refuse( bad.message ); }
	const size = await api.imageSizeOf( file );
	if ( !size ) { return refuse( 'Your browser can’t open this file.' ); }
	const shape = compareShape( size, held );
	if ( shape === 'different' ) { return refuse( 'This file is a different shape, so it may not be the same photo.' ); }
	if ( long( size ) <= long( held ) * 1.05 ) { return refuse( 'This file is no bigger than the copy we have.' ); }
	return { size: size, shape: shape };
}

/**
 * Put a downloaded original in place of a photo's small copy.
 *
 * @param {File} file
 * @param {Object} photo a record with `small`
 * @returns {Promise<Object>} the patch for the record. Rejects with a message to show.
 */
async function takeOriginal( file, photo ) {
	const checked = await checkOriginal( file, photo.small );
	const ext = api.extFromFilename( file.name );
	const r = await api.stashFile( file, ext );
	if ( !r || !r.filekey ) { return refuse( 'We couldn’t upload this file. Try adding it again.' ); }
	if ( r.duplicates ) { return refuse( 'This photo is already on the wiki as File:' + String( r.duplicates[ 0 ] ).replace( /_/g, ' ' ) + '.' ); }
	if ( r.duplicateArchive !== null && r.duplicateArchive !== undefined ) { return refuse( 'This file matches one that was deleted from the wiki.' ); }
	let own = null;
	try { own = api.extractGeo( await api.stashImageInfo( r.filekey ) ); } catch ( e ) { /* best effort */ }
	return {
		id: photo.id, filekey: r.filekey, stashExt: ext, size: checked.size, ownBytes: true,
		exif: mergeExif( photo.exif, own ), original: null, stashState: 'stashed',
		small: Object.assign( {}, photo.small, {
			width: checked.size.width, height: checked.size.height, added: true, turned: checked.shape === 'turned'
		} )
	};
}

// Flickr's own date and place, then the camera's. Only the file has a heading.
function mergeExif( fromSource, fromFile ) {
	const s = fromSource || {}, f = fromFile || {};
	return { gps: s.gps || f.gps || null, date: s.date || f.date || null, heading: f.heading || s.heading || null };
}

/**
 * Pair files with photos by Flickr id.
 *
 * @param {File[]} files
 * @param {Object[]} photos
 * @param {Function} urlOf the Flickr page of a photo
 * @returns {{ pairs: { file: File, photo: Object }[], strays: { name: string, message: string }[] }}
 */
function matchDownloads( files, photos, urlOf ) {
	const byId = new Map();
	photos.forEach( function ( p ) {
		const id = photoIdIn( urlOf( p ) );
		if ( id ) { byId.set( id, p ); }
	} );
	const pairs = [], strays = [], taken = new Set();
	files.forEach( function ( file ) {
		const id = photoIdOf( file.name );
		if ( !id ) {
			strays.push( { name: file.name, message: 'This isn’t the name Flickr gave the file, so we can’t tell which photo it is.' } );
		} else if ( !byId.has( id ) ) {
			strays.push( { name: file.name, message: 'This photo isn’t in the list.' } );
		} else if ( taken.has( id ) ) {
			strays.push( { name: file.name, message: 'You added this photo twice.' } );
		} else {
			taken.add( id );
			pairs.push( { file: file, photo: byId.get( id ) } );
		}
	} );
	return { pairs: pairs, strays: strays };
}

/**
 * Files already on the wiki that link to this Flickr photo, without `File:`.
 * The stash's duplicate check compares bytes, and Flickr's small copies never
 * match an original we already have. A crop shares its photo's link, so this is
 * something to tell the uploader and never a reason to refuse.
 *
 * @param {Object} metadata what /imagefetch said about the photo
 * @returns {Promise<string[]>} never rejects: a failed check costs a warning
 */
const showing = new Map();
function filesShowing( metadata ) {
	const m = metadata || {};
	const id = photoIdIn( m.sourceUrl );
	if ( !id ) { return Promise.resolve( [] ); }
	if ( !showing.has( id ) ) {
		const asked = Promise.resolve().then( function () {
			const pages = [ m.sourceUrl, m.sourceUrlAlias ].filter( ( u ) => photoIdIn( u ) === id )
				.map( ( u ) => decodeURIComponent( u ).replace( /^https?:\/\/(www\.)?/i, 'www.' ).replace( /\/+$/, '' ) );
			return Promise.all( Array.from( new Set( pages ) ).map( ( page ) => mwApi.get( {
				action: 'query', list: 'exturlusage', euquery: page, eunamespace: 6, eulimit: 50, formatversion: 2
			} ) ) );
		} ).then( function ( answers ) {
			const titles = new Set();
			answers.forEach( function ( res ) {
				// The query is a prefix, so photo 123 also brings back 1234.
				( ( res.query && res.query.exturlusage ) || [] ).forEach( function ( f ) {
					if ( photoIdIn( f.url ) === id ) { titles.add( f.title.replace( /^[^:]+:/, '' ) ); }
				} );
			} );
			return Array.from( titles );
		} ).catch( function () { showing.delete( id ); return []; } );
		showing.set( id, asked );
	}
	return showing.get( id );
}

/* ── Files already on the wiki (image-wizard-replace.vue) ─────────────────────
 * Everything uploaded since Flickr's change that is still one of its 1024px
 * copies. A replaced file drops out by itself: allimages reports the
 * current version.
 */
const CHANGED_ON = '2026-12-01T00:00:00Z';
// The long side of the copy Flickr sends of anything bigger, which can round down
// a pixel or two. A smaller file is the original, and already as big as it gets.
function isCopySize( size ) { return long( size ) <= 1024 && long( size ) >= 1022; }
// Flickr strips these from its copies, so a file that has them is the original.
const CAMERA_DETAILS = [ 'Make', 'Model', 'DateTimeOriginal', 'ExposureTime' ];

async function smallWikiFiles() {
	const small = [];
	let cont = {};
	do {
		const res = await mwApi.get( Object.assign( {
			action: 'query', list: 'allimages', aisort: 'timestamp', aidir: 'newer', aistart: CHANGED_ON,
			aiprop: 'dimensions|size|url', ailimit: 'max', formatversion: 2
		}, cont ) );
		( ( res.query && res.query.allimages ) || [] ).forEach( function ( f ) {
			if ( f.width && f.height && isCopySize( f ) ) { small.push( f ); }
		} );
		cont = res.continue || null;
	} while ( cont );

	const chunks = [];
	for ( let i = 0; i < small.length; i += 50 ) { chunks.push( small.slice( i, i + 50 ) ); }
	const found = await api.runPool( chunks, 4, async function ( chunk ) {
		const res = await mwApi.post( {
			action: 'query', titles: chunk.map( ( f ) => f.title ).join( '|' ),
			prop: 'revisions|imageinfo', rvprop: 'content', rvslots: 'main',
			iiprop: 'url|metadata', iiurlwidth: 250, formatversion: 2
		} );
		const pages = new Map( ( ( res.query && res.query.pages ) || [] ).map( ( p ) => [ p.title, p ] ) );
		return chunk.map( function ( f ) {
			const p = pages.get( f.title ) || {};
			const text = ( p.revisions && p.revisions[ 0 ].slots.main.content ) || '';
			const m = /https?:\/\/(?:www\.)?flickr\.com\/photos\/[^/\s|}\]]+\/\d+/i.exec( text );
			const details = ( p.imageinfo && p.imageinfo[ 0 ].metadata ) || [];
			return m && !details.some( ( d ) => CAMERA_DETAILS.indexOf( d.name ) !== -1 ) && {
				title: f.title, width: f.width, height: f.height, page: m[ 0 ],
				thumb: ( p.imageinfo && p.imageinfo[ 0 ].thumburl ) || f.url
			};
		} ).filter( Boolean );
	} );
	// The pool keeps a failure as a value. A list with holes in it would pass
	// for a finished job, so fail the whole load.
	const failed = found.find( ( r ) => r && r.__error );
	if ( failed ) { throw failed.__error; }
	const rows = [].concat( ...found );
	return rows.reverse();   // newest first
}

/**
 * Upload a downloaded original as the new version of a wiki file.
 *
 * @returns {Promise<{ width, height, turned, already, original }>} rejects with a message to show
 */
// One publish at a time, for the reason PUBLISH_CONCURRENCY gives in the api file.
let publishing = Promise.resolve();
function inTurn( task ) {
	const mine = publishing.then( task );
	publishing = mine.catch( function () {} );
	return mine;
}

async function replaceWikiFile( file, row ) {
	const size = await api.imageSizeOf( file );
	// Flickr's own Original, no bigger than ours.
	if ( size && /_o\b/i.test( file.name ) && size.width === row.width && size.height === row.height ) {
		return { width: size.width, height: size.height, already: true, original: true };
	}
	const checked = await checkOriginal( file, row );
	// Two people can be working through the list at once.
	const now = await mwApi.get( { action: 'query', titles: row.title, prop: 'imageinfo', iiprop: 'size', formatversion: 2 } );
	const page = now.query && now.query.pages && now.query.pages[ 0 ];
	const live = page && page.imageinfo && page.imageinfo[ 0 ];
	if ( !live ) { return refuse( 'This file is no longer on the wiki.' ); }
	if ( long( live ) >= long( checked.size ) ) { return { width: live.width, height: live.height, already: true }; }

	const r = await api.stashFile( file, api.extFromFilename( file.name ) );
	if ( !r || !r.filekey ) { return refuse( 'We couldn’t upload this file. Try adding it again.' ); }
	if ( r.duplicates ) { return refuse( 'The full-size photo is already on the wiki as File:' + String( r.duplicates[ 0 ] ).replace( /_/g, ' ' ) + '.' ); }
	await inTurn( function () {
		return api.withApiRetry( function () {
			return api.apiCall( function () {
				return mwApi.postWithEditToken( {
					action: 'upload', filekey: r.filekey, filename: row.title.replace( /^[^:]+:/, '' ),
					comment: 'Full-size original from Flickr', ignorewarnings: 1, assert: 'user'
				} );
			} );
		} );
	} );
	return { width: checked.size.width, height: checked.size.height, turned: checked.shape === 'turned' };
}

module.exports = {
	photoIdOf, photoIdIn, photoUrl, smallCopyFrom, stillSmall, wasRefused, isSmall, compareShape, samePicture,
	takeOriginal, mergeExif, matchDownloads, filesShowing, smallWikiFiles, replaceWikiFile
};
