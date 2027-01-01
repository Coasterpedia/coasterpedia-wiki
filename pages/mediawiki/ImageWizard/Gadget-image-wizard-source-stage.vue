<template>
	<div class="iw-stage iw-stage--source">
		<p v-if="!locals.length && !smalls.length" class="iw-stage__todo">Nothing here needs a source.</p>

		<template v-if="locals.length">
			<div class="iw-stage__head">
				<h2 class="iw-stage__title">Where are these from?</h2>
				<p class="iw-stage__sub">Applies to all your photos unless you set them individually.</p>
			</div>

			<cdx-message v-if="hasMix" type="notice" inline class="iw-source__mixnote">
				This question is about {{ locals.length === 1 ? '1 photo' : locals.length + ' photos' }}. We already know where the other {{ linkedCount === 1 ? 'one is' : linkedCount + ' are' }} from.
			</cdx-message>

			<!-- Batch: one source for everything (found still needs a link per photo) -->
			<template v-if="!perPhotoSource">
				<source-picker :selection="batch" :per-item-fields="false" :current-user="currentUser" @update="onBatchUpdate"></source-picker>

				<div v-if="showBatchFound" class="iw-source__photos">
					<!-- The bulk action used to float right against nothing. Under
					     the heading for the fields it fills, it reads as what it
					     is: a shortcut through the list below it. -->
					<div class="iw-source__bulkhead">
						<h3 class="iw-source__bulktitle">{{ bulkTitle }}</h3>
						<button v-if="locals.length > 1" type="button" class="iw-linkbtn" @click="copyFoundFieldsToAll">{{ bulkCopyLabel }}</button>
					</div>
					<div class="iw-details-list">
						<!-- Named by its own file. The thumbnail says which photo
						     to someone who can see it; the filename is what the
						     row is called everywhere else in the wizard. -->
						<photo-row v-for="f in locals" :key="f.id" :photo="f" :heading="f.name">
							<div v-if="batchFields.licence" class="iw-source__field">
								<label class="iw-source__flabel">Licence template</label>
								<div class="iw-source__inputrow">
									<cdx-text-input :model-value="ps( f.id ).foundLicence || ''" :placeholder="egTemplate" @update:model-value="( v ) => onPhotoUpdate( f.id, { foundLicence: v } )"></cdx-text-input>
									<licence-preview :wikitext="ps( f.id ).foundLicence || ''"></licence-preview>
								</div>
							</div>
							<div v-if="batchFields.author" class="iw-source__field">
								<label class="iw-source__flabel">Author / credit</label>
								<cdx-text-input :model-value="ps( f.id ).author || ''" placeholder="who took it" @update:model-value="( v ) => onPhotoUpdate( f.id, { author: v } )"></cdx-text-input>
							</div>
							<div class="iw-source__field">
								<!-- Only worth a label where a row carries more than
								     one field. Alone under "Link to each original",
								     with the row named above it, the label was the
								     same six words on every row and said nothing. -->
								<label v-if="batchFields.licence || batchFields.author" class="iw-source__flabel">Link to the original</label>
								<cdx-text-input :model-value="ps( f.id ).url || ''" placeholder="https://…" @update:model-value="( v ) => onPhotoUpdate( f.id, { url: v } )"></cdx-text-input>
								<template v-if="lookupNote( f.id )">
									<cdx-message v-if="lookupNote( f.id ).type === 'error'" type="error" inline>{{ lookupNote( f.id ).text }}</cdx-message>
									<p v-else class="iw-source__hint">{{ lookupNote( f.id ).text }}</p>
								</template>
								<p v-if="onWikiFor( f.id ).length" class="iw-source__hint">
									This photo is already on the wiki as
									<template v-for="( t, i ) in onWikiFor( f.id )" :key="t"><a :href="pageUrl( 'File:' + t )" target="_blank" rel="noopener">File:{{ t }}</a>{{ i < onWikiFor( f.id ).length - 1 ? ', ' : '' }}</template>,
									so you may not need to upload this one.
								</p>
								<p v-if="originalNote( f.id )" class="iw-source__hint">
									{{ originalNote( f.id ).text }}<a v-if="originalNote( f.id ).link" :href="originalNote( f.id ).link.href" target="_blank">{{ originalNote( f.id ).link.title }}</a>{{ originalNote( f.id ).tail || '' }}
									<button v-if="originalNote( f.id ).action" type="button" class="iw-linkbtn" @click="onOriginalAction( f.id, originalNote( f.id ).action )">{{ originalNote( f.id ).actionLabel }}</button>
								</p>
							</div>
						</photo-row>
					</div>
				</div>

				<div v-if="locals.length > 1" class="iw-source__perphotorow">
					<button type="button" class="iw-linkbtn" @click="setPerPhotoSource( true )">These are from different places →</button>
				</div>
			</template>

			<!-- Per-photo source (power feature): a full picker for every photo -->
			<template v-else>
				<div class="iw-source__perphotohead">
					<p class="iw-source__note">A source per photo.</p>
					<div class="iw-source__perphotoactions">
						<button v-if="locals.length > 1" type="button" class="iw-linkbtn" @click="copyPhotoSourceToAll">Copy first photo's source to all</button>
						<button type="button" class="iw-linkbtn" @click="setPerPhotoSource( false )">Use one source for all</button>
					</div>
				</div>
				<div class="iw-details-list">
					<photo-row v-for="f in locals" :key="f.id" :photo="f" :heading="f.name">
						<source-picker :selection="ps( f.id )" :per-item-fields="true" :current-user="currentUser" :lookup-note="lookupNote( f.id )" @update="( p ) => onPhotoUpdate( f.id, p )"></source-picker>
						<p v-if="onWikiFor( f.id ).length" class="iw-source__hint">
							This photo is already on the wiki as
							<template v-for="( t, i ) in onWikiFor( f.id )" :key="t"><a :href="pageUrl( 'File:' + t )" target="_blank" rel="noopener">File:{{ t }}</a>{{ i < onWikiFor( f.id ).length - 1 ? ', ' : '' }}</template>,
							so you may not need to upload this one.
						</p>
						<p v-if="originalNote( f.id )" class="iw-source__hint">
							{{ originalNote( f.id ).text }}<a v-if="originalNote( f.id ).link" :href="originalNote( f.id ).link.href" target="_blank">{{ originalNote( f.id ).link.title }}</a>{{ originalNote( f.id ).tail || '' }}
							<button v-if="originalNote( f.id ).action" type="button" class="iw-linkbtn" @click="onOriginalAction( f.id, originalNote( f.id ).action )">{{ originalNote( f.id ).actionLabel }}</button>
						</p>
					</photo-row>
				</div>
			</template>
		</template>

		<originals v-if="smalls.length" :photos="smalls" @patch="patchFiles" @busy="( b ) => { addingOriginals = b; }"></originals>

		<div class="iw-stage__actions">
			<cdx-button weight="primary" action="progressive" :disabled="!canContinue" @click="$emit( 'continue' )">Continue</cdx-button>
		</div>
	</div>
</template>

<script>
// Source & licence for local files (URL/album photos carry their source and skip
// this stage). One source for the whole batch by default — for "found" that
// still means a credit/link per photo, since a link differs for every photo. A
// top-level "different places" toggle (power feature) swaps in a full per-photo
// picker so a single batch can mix own work, found images, and unknowns. Routing
// keys off each photo's source.bypass, so mixed batches flow through correctly.
const { defineComponent, ref, reactive, computed, onMounted, onBeforeUnmount } = require( 'vue' );
const { CdxTextInput, CdxButton, CdxMessage } = require( '@wikimedia/codex' );
const SourcePicker = require( './image-wizard-source-picker.vue' );
const LicencePreview = require( './image-wizard-licence-preview.vue' );
const PhotoRow = require( './image-wizard-photo-row.vue' );
const Originals = require( './image-wizard-originals.vue' );
const api = require( './image-wizard-api.js' );
const flickr = require( './image-wizard-flickr.js' );
const { fieldsFor, buildSource, isSelectionComplete, sourceCfg, lookupFor, needsLookup } = require( './image-wizard-source.js' );
const { EG_TEMPLATE, slugLabel } = require( './image-wizard-licences.js' );

// How long a typed link sits before its licence is looked up. Typing only: a
// click (choosing the source) looks up at once (DR-007).
const LOOKUP_DEBOUNCE_MS = 500;

module.exports = exports = defineComponent( {
	name: 'ImageWizardSourceStage',
	components: { SourcePicker, LicencePreview, PhotoRow, Originals, CdxTextInput, CdxButton, CdxMessage },

	props: { files: { type: Array, default: function () { return []; } } },
	emits: [ 'apply', 'patch-files', 'continue' ],

	setup( props, { emit } ) {
		const currentUser = ( window.mw && mw.config.get( 'wgUserName' ) ) || '';
		const perPhotoSource = ref( false );
		// Batch-shared choices (NOT author/url — those are always per photo).
		const batch = reactive( { branch: null, foundMode: 'known', sourceId: null, licenceId: 'cc-by-sa-4.0', customLicence: '', credit: '' } );
		// Per-photo selection. Always carries author/url/foundLicence; in per-photo
		// mode it also carries branch/source/licence.
		const photoSel = reactive( {} );

		const locals = computed( () => props.files.filter( ( f ) => f.kind === 'file' ) );
		// Every photo we hold a small copy of, wherever it came from.
		const smalls = computed( () => props.files.filter( ( f ) => !!f.small ) );
		const addingOriginals = ref( false );
		// URL/album photos carry their own source and don't appear here. When the
		// batch mixes both, flag that this step only covers the local picks.
		const linkedCount = computed( () => props.files.filter( ( f ) => f.kind === 'url' ).length );
		const hasMix = computed( () => locals.value.length > 0 && linkedCount.value > 0 );
		const batchFields = computed( () => fieldsFor( { branch: batch.branch, foundMode: batch.foundMode, sourceId: batch.sourceId } ) );
		// A logo's optional link is per item too, so it takes the same list.
		const showBatchFound = computed( () => ( batch.branch === 'found' || batch.branch === 'logo' ) && batchFields.value.url );

		// A row carries the link, and for some sources an author and a licence
		// template as well. Both strings say which of those it is: "details" is a
		// lie about a section holding one field, and so is a heading that names
		// only the link when the row asks for three things.
		const bulkTitle = computed( () => {
			if ( batch.branch === 'logo' ) { return 'Where you got each logo (optional)'; }
			return batchFields.value.licence || batchFields.value.author ?
				'Details for each photo' : 'Link to each original';
		} );
		const bulkCopyLabel = computed( () =>
			batchFields.value.licence || batchFields.value.author ?
				'Copy the first photo\u2019s details to all' : 'Copy the first link to all'
		);

		function ps( pid ) { return photoSel[ pid ] || {}; }

		// The selection actually used to build a photo's source.
		function effSel( pid ) {
			const p = photoSel[ pid ] || {};
			if ( perPhotoSource.value ) { return p; }
			return {
				branch: batch.branch, foundMode: batch.foundMode, sourceId: batch.sourceId,
				licenceId: batch.licenceId, customLicence: batch.customLicence, credit: batch.credit,
				author: p.author, url: p.url, foundLicence: p.foundLicence, fetched: p.fetched
			};
		}

		// Flickr and Commons photos, and YouTube videos, each carry their own
		// licence, read from the link. A photo's bytes come back too, and when they are the same
		// picture at a bigger size (the uploader saved a preview), they replace
		// the uploader's copy: see considerOriginal. `lookups` is view state only;
		// the answer itself rides on the photo's selection as `fetched`.
		const lookups = reactive( {} );
		const timers = {};

		/* ── Full-size original ─────────────────────────────────────────────
		 * State lives on the file record as `original`, since this stage
		 * remounts on Back: { url, width, height, ownWidth, ownHeight,
		 * state:'used'|'offered'|'kept'|'duplicate', filekey?, ext?, exif?,
		 * duplicateOf?, own?:{ filekey, stashExt, exif } }. `own` is held only
		 * while the original is in use, so the uploader's copy can come back.
		 */
		// pid -> { url, phase:'checking'|'getting' } while sizes are compared or
		// the original stashes.
		const swapping = reactive( {} );

		function fileOf( pid ) { return props.files.filter( ( f ) => f.id === pid )[ 0 ] || null; }
		function patchFiles( patches ) { if ( patches.length ) { emit( 'patch-files', patches ); } }

		// The link whose answer is current for this photo, or null.
		function originalUrlFor( pid ) {
			const sel = effSel( pid );
			const cfg = sourceCfg( sel );
			const done = cfg && cfg.lookup ? lookupFor( sel ) : null;
			return done ? done.url : null;
		}
		function stillFor( pid, url ) { return !!fileOf( pid ) && originalUrlFor( pid ) === url; }

		function ownSizeOf( f ) {
			if ( f.size && f.size.width ) { return Promise.resolve( f.size ); }
			if ( !f.filekey ) { return Promise.resolve( null ); }
			return api.stashImageInfo( f.filekey ).then(
				( info ) => ( info && info.width ? { width: info.width, height: info.height } : null ),
				() => null
			);
		}

		// Stash the original's bytes and read its size from the stash when the
		// browser couldn't decode it. Throws when it is too big to upload.
		function stashOriginal( blob, ext ) {
			const bad = api.validateUpload( { name: 'original.' + ext, size: blob.size, type: blob.type } );
			if ( bad ) { return Promise.reject( new Error( bad.message ) ); }
			return api.stashFile( blob, ext ).then( function ( r ) {
				if ( !r || !r.filekey ) { throw new Error( 'no filekey' ); }
				return r;
			} );
		}

		function restoreOwn( o ) {
			return o && o.state === 'used' && o.own ?
				{ filekey: o.own.filekey, stashExt: o.own.stashExt, exif: o.own.exif } : {};
		}

		// After a lookup: is the photo on the link a bigger copy of this file?
		async function considerOriginal( pid, url, res ) {
			const f = fileOf( pid );
			// Already settled for this link (a repeat lookup, or a Back into here).
			if ( !f || !res.blob || !res.blob.size || swapping[ pid ] || ( f.original && f.original.url === url ) ) { return; }
			const copy = flickr.smallCopyFrom( res.metadata );
			swapping[ pid ] = { url: url, phase: 'checking' };
			try {
				const ext = api.extFromFilename( ( res.metadata || {} ).suggestedFileName || url );
				let orig = await api.imageSizeOf( res.blob );
				const own = await ownSizeOf( f );
				if ( !stillFor( pid, url ) || !own ) { return; }
				let stashed = null;
				if ( !orig ) {
					// The browser can't decode it (a TIFF, say). Ask the stash instead.
					try {
						stashed = await stashOriginal( res.blob, ext );
						const info = await api.stashImageInfo( stashed.filekey );
						orig = info && info.width ? { width: info.width, height: info.height } : null;
					} catch ( e ) { return; }
					if ( !stillFor( pid, url ) ) { return; }
				}
				// Their copy may beat the one we were sent and still not be the original.
				if ( copy && api.compareToOriginal( own, { width: copy.fullWidth, height: copy.fullHeight } ) === 'larger' ) {
					patchFiles( [ { id: pid, small: Object.assign( {}, copy, { width: own.width, height: own.height, url: url } ) } ] );
				}
				const verdict = api.compareToOriginal( own, orig );
				if ( !verdict ) { return; }
				const original = {
					url: url, width: orig.width, height: orig.height,
					ownWidth: own.width, ownHeight: own.height, ext: ext, copy: !!copy,
					exif: api.exifFromMetadata( res.metadata || {} ),
					filekey: stashed ? stashed.filekey : null,
					duplicateOf: stashed && stashed.duplicates ? stashed.duplicates[ 0 ] : null,
					state: 'offered'
				};
				if ( verdict === 'larger' ) {
					delete swapping[ pid ];
					await useOriginal( pid, original, res.blob );
				} else {
					patchFiles( [ { id: pid, original: original } ] );
				}
			} finally {
				if ( swapping[ pid ] && swapping[ pid ].phase === 'checking' ) { delete swapping[ pid ]; }
			}
		}

		// Publish the original instead of the uploader's copy. `blob` is there
		// on the first pass; after a Back it has gone, so the link is fetched again.
		async function useOriginal( pid, original, blob ) {
			const f = fileOf( pid );
			const url = original.url;
			if ( !f || swapping[ pid ] ) { return; }
			swapping[ pid ] = { url: url, phase: 'getting' };
			try {
				let o = Object.assign( {}, original );
				if ( !o.filekey && !o.duplicateOf ) {
					if ( !blob ) {
						const res = await api.fetchRemote( url );
						blob = res && res.blob;
						if ( !blob ) { throw new Error( 'no bytes' ); }
					}
					const r = await stashOriginal( blob, o.ext );
					o.filekey = r.filekey;
					o.duplicateOf = r.duplicates ? r.duplicates[ 0 ] : null;
				}
				if ( !stillFor( pid, url ) ) { return; }
				const live = fileOf( pid );
				if ( o.duplicateOf ) {
					// Already on the wiki at full size: say so and keep their copy.
					patchFiles( [ { id: pid, original: Object.assign( o, { state: 'duplicate' } ) } ] );
					return;
				}
				const ownExif = live.exif || null;
				const exif = {
					gps: ( o.exif && o.exif.gps ) || ( ownExif && ownExif.gps ) || null,
					date: ( o.exif && o.exif.date ) || ( ownExif && ownExif.date ) || null,
					heading: ( ownExif && ownExif.heading ) || null
				};
				patchFiles( [ {
					id: pid, filekey: o.filekey, stashExt: o.ext, exif: exif, small: heldAs( live, o.width, o.height ),
					original: Object.assign( o, {
						state: 'used',
						own: { filekey: live.filekey, stashExt: live.stashExt || null, exif: ownExif }
					} )
				} ] );
			} catch ( e ) {
				// Their own copy still publishes. Leave a way to try again.
				if ( stillFor( pid, url ) && !( fileOf( pid ).original ) ) {
					patchFiles( [ { id: pid, original: Object.assign( {}, original, { state: 'offered' } ) } ] );
				}
			} finally {
				delete swapping[ pid ];
			}
		}

		function keepOwn( pid ) {
			const f = fileOf( pid );
			const o = f && f.original;
			if ( !o || o.state !== 'used' ) { return; }
			const kept = Object.assign( {}, o, { state: 'kept' } );
			delete kept.own;
			patchFiles( [ Object.assign( { id: pid, original: kept, small: heldAs( f, o.ownWidth, o.ownHeight ) }, restoreOwn( o ) ) ] );
		}

		// `small` with the size of the copy now being uploaded.
		function heldAs( f, width, height ) {
			return f.small ? Object.assign( {}, f.small, { width: width, height: height } ) : null;
		}

		function onOriginalAction( pid, action ) {
			const f = fileOf( pid );
			if ( action === 'keep' ) { keepOwn( pid ); } else if ( f && f.original ) { useOriginal( pid, f.original, null ); }
		}

		// A swap belongs to one link on a source that is read. Change either and
		// the uploader's own copy comes back.
		function syncOriginals() {
			const patches = [];
			locals.value.forEach( function ( f ) {
				const o = f.original;
				const url = originalUrlFor( f.id );
				const patch = {};
				if ( o && o.url !== url ) { Object.assign( patch, { original: null }, restoreOwn( o ) ); }
				if ( f.small && f.small.url !== url ) { patch.small = null; }
				if ( Object.keys( patch ).length ) { patches.push( Object.assign( { id: f.id }, patch ) ); }
			} );
			patchFiles( patches );
		}

		function dims( w, h ) { return w + ' × ' + h; }

		// The line about the original under a photo's link, or null.
		function originalNote( pid ) {
			const f = fileOf( pid );
			const cfg = sourceCfg( effSel( pid ) );
			const url = originalUrlFor( pid );
			if ( !f || !cfg || !url ) { return null; }
			const busy = swapping[ pid ];
			if ( busy && busy.url === url ) {
				return { text: busy.phase === 'checking' ?
					'Comparing your copy with the photo on ' + cfg.label + '…' :
					'Getting the photo from ' + cfg.label + '…' };
			}
			const o = f.original;
			if ( !o || o.url !== url ) { return null; }
			const theirs = dims( o.width, o.height ), yours = dims( o.ownWidth, o.ownHeight );
			// Bigger than theirs, but not the original either.
			if ( o.copy && ( o.state === 'used' || o.state === 'kept' ) ) {
				return o.state === 'used' ?
					{ text: 'We’ll upload the copy ' + cfg.label + ' sent us (' + theirs + ') instead of yours (' + yours + ').', action: 'keep', actionLabel: 'Keep my copy' } :
					{ text: 'You’re uploading your copy (' + yours + '). ' + cfg.label + ' sent us one at ' + theirs + '.', action: 'use', actionLabel: 'Use the bigger copy' };
			}
			if ( o.state === 'used' ) {
				return { text: 'We’ll upload the full-size photo from ' + cfg.label + ' (' + theirs + ') instead of your copy (' + yours + ').', action: 'keep', actionLabel: 'Keep my copy' };
			}
			if ( o.state === 'offered' ) {
				return { text: cfg.label + ' has this photo at ' + theirs + '. Your copy is ' + yours + ' and a different shape, so you may have cropped it.', action: 'use', actionLabel: o.copy ? 'Use the bigger copy' : 'Use the full-size photo' };
			}
			if ( o.state === 'kept' ) {
				return { text: 'You’re uploading your copy (' + yours + '). ' + cfg.label + ' has it at ' + theirs + '.', action: 'use', actionLabel: 'Use the full-size photo' };
			}
			if ( o.state === 'duplicate' ) {
				const title = 'File:' + String( o.duplicateOf ).replace( /_/g, ' ' );
				return {
					text: 'The full-size photo is already on the wiki as ',
					link: { title: title, href: mw.util.getUrl( title ) },
					tail: ', so you may not need to upload this one.'
				};
			}
			return null;
		}

		// Files already showing the Flickr photo on this link. It rides on the lookup's
		// answer, so changing the link drops it and Back keeps it.
		function onWikiFor( pid ) {
			const f = lookupFor( effSel( pid ) ), o = ( fileOf( pid ) || {} ).original;
			return sourceCfg( effSel( pid ) ) && f && f.onWiki && !( o && o.state === 'duplicate' ) ? f.onWiki : [];
		}
		function pageUrl( title ) { return mw.util.getUrl( title ); }

		function lookUp( pid ) {
			const sel = effSel( pid );
			if ( !needsLookup( sel ) ) { return; }
			const url = String( sel.url ).trim();
			const cfg = sourceCfg( sel );
			if ( lookups[ pid ] && lookups[ pid ].url === url && lookups[ pid ].state === 'pending' ) { return; }
			lookups[ pid ] = { url: url, state: 'pending' };
			function fail( text ) { lookups[ pid ] = { url: url, state: 'error', text: text }; }
			api.fetchRemote( url ).then( function ( res ) {
				// A newer link, or another source, has overtaken this answer.
				const now = effSel( pid );
				if ( String( now.url || '' ).trim() !== url || now.sourceId !== sel.sourceId ) { return; }
				if ( res.kind === 'collection' ) {
					fail( 'That link is to an album. Link to this one photo instead.' );
					return;
				}
				const got = api.buildFetchedSource( res.metadata );
				if ( got.sourceId !== sel.sourceId ) {
					fail( cfg.video ? 'That link isn’t to a video on ' + cfg.name + '.' : 'That link isn’t a photo on ' + cfg.label + '.' );
					return;
				}
				if ( !got.license || got.license === 'unsure' ) {
					fail( cfg.label + ' didn’t tell us the licence for that photo.' );
					return;
				}
				delete lookups[ pid ];
				const p = photoSel[ pid ] || {};
				const typed = ( p.author || '' ).trim();
				photoSel[ pid ] = Object.assign( {}, p, {
					fetched: { url: url, license: got.license, cards: got.cards, author: got.author, sourceUrl: got.url, title: ( res.metadata || {} ).title || '' },
					// Keep a credit the uploader typed. One filled in from an
					// earlier link belongs to that link, so it is replaced.
					author: typed && !( p.fetched && p.fetched.author === p.author ) ? p.author : got.author
				} );
				commitAll();
				considerOriginal( pid, url, res );
				flickr.filesShowing( res.metadata ).then( function ( titles ) {
					const f = lookupFor( photoSel[ pid ] );
					if ( !titles.length || !f || f.url !== url ) { return; }
					photoSel[ pid ] = Object.assign( {}, photoSel[ pid ], { fetched: Object.assign( {}, f, { onWiki: titles } ) } );
					commitAll();
				} );
			} ).catch( function ( err ) {
				if ( String( effSel( pid ).url || '' ).trim() !== url ) { return; }
				const why = err && err.message ? err.message : '';
				// The service's answer about a video already says what to do.
				if ( cfg.video ) { fail( why || 'We couldn’t check that video’s licence on ' + cfg.name + '. Try again later.' ); return; }
				fail( ( why ? why + ' ' : '' ) + 'Check that the link goes to this photo on ' + cfg.label + '.' );
			} );
		}

		function scheduleLookup( pid, delay ) {
			clearTimeout( timers[ pid ] );
			if ( delay ) { timers[ pid ] = setTimeout( function () { lookUp( pid ); }, delay ); } else { lookUp( pid ); }
		}
		function lookUpAll() { locals.value.forEach( function ( f ) { scheduleLookup( f.id, 0 ); } ); }

		// The line under a photo's link: checking, what the source says, or why
		// it couldn't be read. Null when the source takes no lookup.
		function lookupNote( pid ) {
			const sel = effSel( pid );
			const cfg = sourceCfg( sel );
			if ( !cfg || !cfg.lookup ) { return null; }
			const done = lookupFor( sel );
			// A video is named, so a link to the wrong one shows.
			if ( done && cfg.video ) {
				return { type: 'ok', text: ( done.title ? '“' + done.title + '”' : 'That video' ) + ( done.author ? ' by ' + done.author : '' ) +
					' is ' + slugLabel( done.license ) + ' on ' + cfg.name + '.' };
			}
			if ( done ) { return { type: 'ok', text: 'On ' + cfg.label + ' this photo is ' + slugLabel( done.license ) + '.' }; }
			const l = lookups[ pid ];
			if ( !l || l.url !== String( sel.url || '' ).trim() ) { return null; }
			if ( l.state === 'error' ) { return { type: 'error', text: l.text }; }
			return { type: 'pending', text: 'Checking the licence on ' + ( cfg.name || cfg.label ) + '…' };
		}

		function onBatchUpdate( p ) { Object.assign( batch, p ); commitAll(); lookUpAll(); }
		function onPhotoUpdate( pid, p ) {
			photoSel[ pid ] = Object.assign( {}, photoSel[ pid ], p );
			commitAll();
			scheduleLookup( pid, 'url' in p ? LOOKUP_DEBOUNCE_MS : 0 );
		}

		function setPerPhotoSource( on ) {
			perPhotoSource.value = on;
			if ( on ) {
				// Seed each not-yet-set photo from the batch choice, so per-photo
				// starts from what you already picked; keep any prior per-photo edits.
				locals.value.forEach( function ( f ) {
					const p = photoSel[ f.id ] || {};
					if ( !p.branch ) {
						photoSel[ f.id ] = Object.assign( {}, p, {
							branch: batch.branch, foundMode: batch.foundMode, sourceId: batch.sourceId,
							licenceId: batch.licenceId, customLicence: batch.customLicence, credit: batch.credit
						} );
					}
				} );
			}
			commitAll();
			lookUpAll();
		}
		function copyPhotoSourceToAll() {
			const first = locals.value[ 0 ];
			if ( !first ) { return; }
			const src = Object.assign( {}, photoSel[ first.id ] );
			locals.value.forEach( function ( f ) { photoSel[ f.id ] = Object.assign( {}, src ); } );
			commitAll();
			lookUpAll();
		}
		function copyFoundFieldsToAll() {
			const first = locals.value[ 0 ];
			if ( !first ) { return; }
			const f0 = photoSel[ first.id ] || {};
			locals.value.forEach( function ( f ) {
				photoSel[ f.id ] = Object.assign( {}, photoSel[ f.id ], { author: f0.author, url: f0.url, foundLicence: f0.foundLicence, fetched: f0.fetched } );
			} );
			commitAll();
			lookUpAll();
		}

		function commitAll() {
			const patches = [];
			locals.value.forEach( function ( f ) {
				const built = buildSource( effSel( f.id ), currentUser );
				// Never let an incomplete selection wipe a source the photo already
				// has. buildSource returns null until the branch is answered, and
				// this stage remounts on every Back into it — without this guard
				// that remount clears the whole batch before the user sees it.
				if ( !built && f.source ) { return; }
				patches.push( { id: f.id, source: built } );
			} );
			if ( patches.length ) { emit( 'apply', patches ); }
			syncOriginals();
		}

		// Re-entering the stage: restore the answers from what was committed.
		// The stage owns `batch` locally and is not kept alive, so without this
		// Back lands on a blank picker even though every photo has a source.
		function seedFromFiles() {
			const rows = locals.value;
			const sels = rows.map( function ( f ) { return ( f.source && f.source.sel ) || null; } );
			if ( !sels.some( Boolean ) ) { return false; }
			// Batch-level answers differing between photos means this batch was
			// built in per-photo mode, so come back into that mode.
			function shared( sel ) {
				return JSON.stringify( sel ?
					[ sel.branch, sel.foundMode, sel.sourceId, sel.licenceId, sel.customLicence, sel.credit ] : null );
			}
			const mixed = sels.some( function ( sel ) { return shared( sel ) !== shared( sels[ 0 ] ); } );
			perPhotoSource.value = mixed;
			rows.forEach( function ( f, i ) {
				if ( sels[ i ] ) { photoSel[ f.id ] = Object.assign( {}, sels[ i ] ); }
			} );
			const first = sels.filter( Boolean )[ 0 ];
			if ( !mixed && first ) {
				Object.assign( batch, {
					branch: first.branch || null,
					foundMode: first.foundMode || 'known',
					sourceId: first.sourceId || null,
					licenceId: first.licenceId || 'cc-by-sa-4.0',
					customLicence: first.customLicence || '',
					credit: first.credit || ''
				} );
			}
			return true;
		}

		// Held while an original stashes: the swap patches the record, and a
		// stage that has gone can no longer send it.
		const canContinue = computed( () => locals.value.length + smalls.value.length > 0 &&
			!Object.keys( swapping ).length && !addingOriginals.value &&
			locals.value.every( function ( f ) { return isSelectionComplete( effSel( f.id ) ); } ) );

		// Routing in main only enters Source when there are local picks, so this
		// just seeds the batch source onto them. (It used to auto-`continue` when
		// empty, which sprang Back straight forward again — that skip now lives in
		// the router, not here.)
		onMounted( function () {
			// Seeding restores what is already committed, so there is nothing to
			// write; only a genuinely fresh entry commits.
			if ( !seedFromFiles() ) { commitAll(); }
			lookUpAll();
		} );
		onBeforeUnmount( function () { Object.keys( timers ).forEach( function ( k ) { clearTimeout( timers[ k ] ); } ); } );

		return {
			currentUser, egTemplate: EG_TEMPLATE,
			perPhotoSource, batch, locals, smalls, addingOriginals, patchFiles, linkedCount, hasMix, batchFields, showBatchFound, canContinue,
			bulkTitle, bulkCopyLabel,
			ps, lookupNote, originalNote, onWikiFor, pageUrl, onOriginalAction, onBatchUpdate, onPhotoUpdate, setPerPhotoSource, copyPhotoSourceToAll, copyFoundFieldsToAll
		};
	}
} );
</script>
