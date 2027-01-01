<template>
	<div class="iw-stage iw-stage--upload">

		<!-- Embedded (in-place) runs have no inputs as a rule: the article's own
		     slot was the drop zone. The exception is a run opened from the upload
		     button's "From link" item, which gets the link box and nothing else —
		     single photos only, since this journey has no Cull stage to triage an
		     album in. Everything below — the queue, the duplicate/oversize/
		     signed-out surfaces, Retry — is shared. -->
		<div v-if="!embedded || linkEntry" class="iw-upload-inputs" :class="{ 'iw-upload-inputs--busy': uploading || fetchingBatch }">
			<!-- label + hidden input: clicking anywhere opens the picker natively -->
			<label
				v-if="!embedded"
				class="iw-dropzone"
				:class="{ 'iw-dropzone--over': dragOver }"
				@dragover.prevent="dragOver = true"
				@dragleave.prevent="dragOver = false"
				@drop.prevent="onDrop"
			>
				<cdx-icon :icon="cdxIconUpload" class="iw-dropzone__icon"></cdx-icon>
				<span class="iw-dropzone__text">Drop photos here, or click to choose</span>
				<input type="file" accept="image/*" multiple class="iw-dropzone__input" @change="onPick">
			</label>

			<div class="iw-linkrow">
				<cdx-text-input
					ref="urlInput"
					v-model="urlDraft"
					class="iw-linkrow__input"
					:placeholder="embedded ? 'Paste a Flickr / Commons / Geograph / Wikimapia link' : '…or paste a Flickr / Commons / Geograph / Wikimapia link'"
					:disabled="fetchingUrl"
					@keydown.enter="submitUrl"
				></cdx-text-input>
				<cdx-button weight="primary" action="progressive" :disabled="!urlDraft.trim() || fetchingUrl" @click="submitUrl">
					<cdx-icon :icon="cdxIconLink"></cdx-icon> {{ fetchingUrl ? 'Fetching…' : 'Add link' }}
				</cdx-button>
			</div>
			<p class="iw-linkrow__hint">Supported: Flickr, Commons, Geograph, Geograph Deutschland, Wikimapia. {{ embedded ? 'Link to a single photo, one at a time.' : 'An album/category link imports the set.' }}</p>
			<p v-if="!embedded" class="iw-linkrow__hint">Flickr links only give us a small copy. For full size, download the original from Flickr and drop it above without renaming it. We’ll fill in its licence and credit.</p>
			<cdx-message v-if="urlError" type="error" inline>
				{{ urlError }}
			</cdx-message>
		</div>

		<!-- Outside the inputs block on purpose: a pick can be refused before it
		     ever reaches the queue (wrong type, too big, over the ceiling), and in
		     an embedded run that block isn't rendered — leaving the refusal
		     invisible and the photo silently gone. -->
		<cdx-message v-if="rejected.length" type="error" inline>
			<p>These couldn’t be added:</p>
			<ul class="iw-dupe-list">
				<li v-for="( r, i ) in rejected" :key="i">{{ r.name }} — {{ r.message }}</li>
			</ul>
			<!-- Nothing got through at all. In an embedded run there is no drop zone
			     to try again in, so say what the exit is rather than leaving a
			     disabled Continue to be puzzled over. -->
			<p v-if="reviewing && !stashedFiles.length">
				{{ embedded ? 'There’s nothing left to upload — close this and try again with a different photo.' : 'There’s nothing left to upload — choose a different photo above.' }}
			</p>
		</cdx-message>

		<!-- Queue stays put; rows show their own upload state inline -->
		<div v-if="files.length || pendingAlbum" class="iw-queue">
			<cdx-card v-if="pendingAlbum" class="iw-queue__album">
				<template #title>Album import</template>
				<template #description>{{ pendingAlbum.candidates.length }} photo(s) — {{ pendingAlbum.url }}</template>
				<template #supporting-text>
					<cdx-button weight="quiet" action="destructive" @click="$emit( 'remove-album' )">Remove</cdx-button>
				</template>
			</cdx-card>

			<ul class="iw-queue__list">
				<li v-for="f in files" :key="f.id" class="iw-queue__item">
					<img v-if="f.thumb" :src="f.thumb" class="iw-queue__thumb" alt="">
					<span class="iw-queue__name">{{ f.name }}</span>
					<cdx-info-chip v-if="f.stashState && f.stashState !== 'queued'" :status="chipStatus( f )">
						{{ stateLabel( f ) }}
					</cdx-info-chip>
					<cdx-button v-if="!uploading" weight="quiet" aria-label="Remove" @click="removeOne( f.id )">
						<cdx-icon :icon="cdxIconTrash"></cdx-icon>
					</cdx-button>
				</li>
			</ul>
		</div>

		<cdx-message v-if="smallCount" type="notice" inline>
			Flickr only sent us a small copy of {{ smallCount === 1 ? '1 photo' : smallCount + ' photos' }}. You can add the full-size {{ smallCount === 1 ? 'file' : 'files' }} in the next step.
		</cdx-message>

		<cdx-message v-if="onWikiFiles.length" type="warning" inline>
			<p>{{ onWikiFiles.length === 1 ? 'This photo is already on the wiki. Remove it if you don’t need it twice.' : 'These photos are already on the wiki. Remove any you don’t need twice.' }} A crop or another version is fine to keep.</p>
			<ul class="iw-dupe-list">
				<li v-for="f in onWikiFiles" :key="f.id">
					{{ f.name }} →
					<template v-for="( t, i ) in f.onWiki" :key="t">
						<a :href="pageUrl( 'File:' + t )" target="_blank" rel="noopener">{{ t }}</a><span v-if="i < f.onWiki.length - 1">, </span>
					</template>
					<button v-if="!uploading" type="button" class="iw-linkbtn" :aria-label="'Remove ' + f.name" @click="removeOne( f.id )">Remove</button>
				</li>
			</ul>
		</cdx-message>

		<cdx-message v-if="reviewing && authLostFiles.length" type="warning" inline>
			<p>
				<strong>You’ve been signed out.</strong>
				Your {{ authLostFiles.length }} photo(s) are still here, and nothing is lost.
				We can’t prepare them until you sign back in.
			</p>
			<p>
				<a :href="loginUrl" target="_blank" rel="noopener">Sign in again in a new tab</a>,
				come back to this one, then press Retry. Don’t reload this page, because the queue
				only exists here.
			</p>
		</cdx-message>
		<cdx-message v-if="reviewing && errorFiles.length" type="error" inline>
			{{ errorFiles.length }} file(s) couldn't be prepared. Retry, or remove them and continue.
		</cdx-message>
		<cdx-message v-if="reviewing && duplicateFiles.length" type="warning" inline>
			<p>Already on the wiki. Remove these to continue:</p>
			<ul class="iw-dupe-list">
				<li v-for="f in duplicateFiles" :key="f.id">
					{{ f.name }} →
					<template v-for="( dup, i ) in ( f.duplicateOf || [] )" :key="dup">
						<a :href="pageUrl( 'File:' + dup )" target="_blank" rel="noopener">{{ dup }}</a><span v-if="i < f.duplicateOf.length - 1">, </span>
					</template>
				</li>
			</ul>
		</cdx-message>
		<cdx-message v-if="reviewing && archiveFiles.length" type="warning" inline>
			<p>These match files that were previously <strong>deleted</strong>. Remove them to continue:</p>
			<ul class="iw-dupe-list">
				<li v-for="f in archiveFiles" :key="f.id">
					{{ f.name }}<template v-if="f.duplicateArchiveOf"> →
						<a :href="pageUrl( 'File:' + f.duplicateArchiveOf )" target="_blank" rel="noopener">{{ f.duplicateArchiveOf }}</a>
					</template>
				</li>
			</ul>
		</cdx-message>
		<cdx-message v-if="reviewing && unusableFiles.length" type="error" inline>
			<p>These can’t be uploaded. Remove them to continue:</p>
			<ul class="iw-dupe-list">
				<li v-for="f in unusableFiles" :key="f.id">{{ f.name }} — {{ f.error }}</li>
			</ul>
		</cdx-message>

		<div v-if="uploading || fetchingBatch" class="iw-progress">
			<span class="iw-progress__text">{{ identifying ? 'Looking up on Flickr:' : ( fetchingBatch ? 'Fetching' : 'Preparing' ) }} {{ progress.done }} of {{ progress.total }}…</span>
			<cdx-progress-bar :aria-label="identifying ? 'Looking up photos on Flickr' : ( fetchingBatch ? 'Fetching linked photos' : 'Preparing photos' )" inline></cdx-progress-bar>
		</div>

		<div class="iw-stage__actions">
			<template v-if="uploading">
				<cdx-button weight="quiet" action="destructive" @click="cancelStash">Cancel</cdx-button>
			</template>
			<template v-else-if="reviewing">
				<!-- Retry is the PRIMARY action when the only problem is a lapsed
				     session: it's the one that recovers the work, so it shouldn't sit
				     next to a highlighted button that throws it away. -->
				<cdx-button
					v-if="errorFiles.length || authLostFiles.length"
					:weight="authLostFiles.length ? 'primary' : 'normal'"
					:action="authLostFiles.length ? 'progressive' : 'default'"
					@click="startStash"
				>Retry</cdx-button>
				<cdx-button
					v-if="!authLostFiles.length"
					weight="primary"
					action="progressive"
					:disabled="!canProceed"
					@click="proceedFromReview"
				>{{ errorFiles.length ? 'Remove failed & continue' : 'Continue' }}</cdx-button>
			</template>
			<template v-else>
				<cdx-button weight="primary" action="progressive" :disabled="!canContinue" @click="startStash">Continue</cdx-button>
			</template>
		</div>
	</div>
</template>

<script>
// Owns file handling and the batch STASH step. Adding files is instant — File
// objects sit in a non-reactive per-instance map and only upload to the stash
// when the user commits with Continue, as a cancellable batch shown INLINE:
// the queue stays put and each row flips Queued → Preparing… → Ready / Already
// on wiki / Failed, with a small progress line + Cancel. Errors and duplicates
// surface inline (no separate screen) before the tagging flow.
//
// A pasted link resolves through /imagefetch on "Add link", which classifies the
// URL itself so there is no client-side sniffing. A single item's bytes join the
// SAME queue/stash pipeline as a local pick (localFiles holds a Blob instead of
// a File); an album hands back a candidate list for the Cull stage, which owns
// its own fetch+stash loop.
//
// Codex throughout so it inherits Citizen theming; the drop zone is a native
// label wrapping a hidden input (Codex has no file-drop component).
const { defineComponent, ref, reactive, computed, onMounted, nextTick } = require( 'vue' );
const { CdxTextInput, CdxButton, CdxCard, CdxInfoChip, CdxIcon, CdxProgressBar, CdxMessage } = require( '@wikimedia/codex' );
const { cdxIconUpload, cdxIconTrash, cdxIconLink } = require( './icons.json' );
const api = require( './image-wizard-api.js' );
const flickr = require( './image-wizard-flickr.js' );

function pageUrl( title ) {
	if ( window.mw && mw.util && mw.util.getUrl ) { return mw.util.getUrl( title ); }
	const path = ( window.mw && mw.config.get( 'wgArticlePath' ) ) || '/wiki/$1';
	return path.replace( '$1', encodeURIComponent( title.replace( / /g, '_' ) ) );
}

function guid() {
	if ( window.crypto && crypto.randomUUID ) { return crypto.randomUUID(); }
	return 'x' + Date.now() + '-' + Math.random().toString( 16 ).slice( 2 );
}
function extOf( name ) {
	const m = String( name || '' ).match( /\.([a-z0-9]{2,5})(?:\?|#|$)/i );
	return m ? m[ 1 ].toLowerCase() : 'jpg';
}

module.exports = exports = defineComponent( {
	name: 'ImageWizardUploadStage',
	components: { CdxTextInput, CdxButton, CdxCard, CdxInfoChip, CdxIcon, CdxProgressBar, CdxMessage },

	props: {
		files:        { type: Array, default: function () { return []; } },
		// Free slots under the queue ceiling, from main.
		remaining:    { type: Number, default: api.MAX_QUEUE },
		pendingAlbum: { type: Object, default: null },
		// In-place mode: no inputs of our own, and the files below are already
		// picked. The stage still runs — this is where every photo is validated,
		// stashed, deduped and EXIF-read — it just has nothing to ask for.
		embedded:     { type: Boolean, default: false },
		// File objects handed in by the in-place trigger (drop or OS picker).
		incoming:     { type: Array, default: function () { return []; } },
		// Source links handed over by another site (?iw-url=), fetched on mount.
		incomingUrls: { type: Array, default: function () { return []; } },
		// Embedded run opened from "From link": show the link box, single photos only.
		linkEntry:    { type: Boolean, default: false }
	},

	emits: [ 'add-files', 'update', 'add-album', 'remove-album', 'remove', 'continue', 'incoming-taken' ],

	setup( props, { emit } ) {
		// Non-reactive store of the actual bytes, keyed by record id, held only
		// until each is stashed — a File for a local pick, a Blob for a fetched
		// URL. Kept out of main's reactive state on purpose.
		const localFiles = new Map();
		// Lookups still running for linked photos (flickr.filesShowing).
		const checks = [];

		const urlDraft    = ref( '' );
		const urlInput    = ref( null );
		const dragOver    = ref( false );
		const uploading   = ref( false );
		const reviewing   = ref( false );
		const fetchingUrl = ref( false );
		// Handed-over links being fetched (progress counts them the way it counts
		// the stash).
		const fetchingBatch = ref( false );
		// The same, while dropped Flickr downloads are being looked up.
		const identifying = ref( false );
		const urlError    = ref( '' );
		const rejected    = ref( [] ); // pre-flight-rejected picks: [{ name, message }]
		const progress    = reactive( { done: 0, total: 0 } );
		let cancelRequested = false;

		const canContinue    = computed( () => !fetchingBatch.value && ( props.files.length > 0 || !!props.pendingAlbum ) );
		const errorFiles     = computed( () => props.files.filter( ( f ) => f.stashState === 'error' ) );
		const duplicateFiles = computed( () => props.files.filter( ( f ) => f.stashState === 'duplicate' ) );
		// Byte-identical to a DELETED file — a distinct, also-blocking case.
		const archiveFiles   = computed( () => props.files.filter( ( f ) => f.stashState === 'duplicate-archive' ) );
		// Permanently unusable (bad/mislabeled/oversize) — must be removed, not retried.
		const unusableFiles  = computed( () => props.files.filter( ( f ) => f.stashState === 'rejected' ) );
		// Session lapsed — recoverable, but only after signing back in.
		const authLostFiles  = computed( () => props.files.filter( ( f ) => f.stashState === 'auth' ) );
		const stashedFiles   = computed( () => props.files.filter( ( f ) => f.stashState === 'stashed' ) );
		// The same Flickr photo is on the wiki under these names. Its bytes differ, so
		// the stash didn't catch it; a file it did catch has its own message.
		const onWikiFiles    = computed( () => props.files.filter( ( f ) => f.onWiki && f.onWiki.length && f.stashState !== 'duplicate' ) );
		const smallCount     = computed( () => props.files.filter( flickr.isSmall ).length );
		// Can only move on with at least one good file and no blocking dup/archive/unusable.
		// authLost blocks too — not because the photo is bad, but the opposite: these
		// are recoverable, and the only way past this gate is the destructive
		// "remove failed & continue", which would silently bin work that a sign-in
		// would have saved.
		const canProceed     = computed( () =>
			duplicateFiles.value.length === 0 && archiveFiles.value.length === 0 &&
			unusableFiles.value.length === 0 && authLostFiles.value.length === 0 &&
			stashedFiles.value.length > 0 );

		function stateLabel( f ) {
			switch ( f.stashState ) {
				case 'stashing':          return 'Preparing…';
				case 'duplicate':         return 'Already on wiki';
				case 'duplicate-archive': return 'Matches a deleted file';
				case 'rejected':          return 'Can’t upload';
				case 'auth':              return 'Signed out';
				case 'error':             return 'Failed';
				case 'stashed':           return 'Ready';
				default:                  return 'Queued';
			}
		}
		function chipStatus( f ) {
			switch ( f.stashState ) {
				case 'duplicate':         return 'warning';
				case 'duplicate-archive': return 'warning';
				case 'rejected':          return 'error';
				// Warning, not error: nothing is wrong with the photo and nothing is
				// lost — it's waiting on the user, which is what warning means here.
				case 'auth':              return 'warning';
				case 'error':             return 'error';
				case 'stashing':          return 'notice';
				default:                  return 'success';
			}
		}

		// ── Add (instant; editing invalidates a prior review) ────────────────
		// Pre-flight each pick (empty / oversize / unaccepted extension) BEFORE it
		// ever reaches the stash; rejects are surfaced by name and never queued.
		function addLocalFiles( fileList ) {
			const arr = Array.prototype.slice.call( fileList )
				.filter( ( f ) => f && f.type.indexOf( 'image/' ) === 0 );
			if ( !arr.length ) { return Promise.resolve(); }
			reviewing.value = false;
			rejected.value = [];
			const shells = [];
			arr.forEach( ( file ) => {
				const bad = api.validateUpload( { name: file.name, size: file.size, type: file.type } );
				if ( bad ) { rejected.value.push( { name: file.name, message: bad.message } ); return; }
				// Over the queue ceiling — named in the same rejected list as any
				// other refusal, so nothing is dropped without the user being told.
				if ( shells.length >= props.remaining ) {
					rejected.value.push( {
						name: file.name,
						message: 'over the ' + api.MAX_QUEUE + '-photo limit for one upload'
					} );
					return;
				}
				const id = guid();
				localFiles.set( id, file );
				// thumb starts null and fills in from the downscaled preview below —
				// the row (name + status) still appears the instant the file lands.
				shells.push( { id: id, kind: 'file', name: file.name, thumb: null, exif: null, stashState: 'queued' } );
			} );
			if ( !shells.length ) { return Promise.resolve(); }
			emit( 'add-files', shells );
			shells.forEach( ( s ) => attachPreview( s.id, localFiles.get( s.id ) ) );
			return identifyDownloads( shells );
		}

		// ── Flickr downloads (image-wizard-flickr.js) ────────────────────────
		// A download's name carries its photo id, so its licence, credit and date
		// can be read without asking. It then behaves like a pasted link (no Source
		// step) that publishes the uploader's own file. Anything that doesn't check
		// out stays an ordinary local pick.
		async function identifyDownloads( shells ) {
			const seen = new Set();
			const todo = [], swaps = [];
			shells.forEach( function ( s ) {
				const id = flickr.photoIdOf( s.name );
				if ( !id ) { return; }
				const queued = props.files.find( ( f ) => f.id !== s.id && flickr.photoIdIn( ( f.source || {} ).url || f.sourceUrl ) === id );
				if ( seen.has( id ) || ( queued && !flickr.isSmall( queued ) ) ) {
					rejected.value.push( { name: s.name, message: 'that photo is already in the queue' } );
					removeOne( s.id );
				} else if ( queued ) {
					swaps.push( replaceSmall( queued, s ) );
				} else {
					todo.push( { id: s.id, url: flickr.photoUrl( id ), file: localFiles.get( s.id ) } );
				}
				seen.add( id );
			} );
			progress.total = todo.length;
			progress.done  = 0;
			identifying.value = fetchingBatch.value = todo.length > 0;
			await Promise.all( swaps );
			if ( !todo.length ) { return; }
			await api.runPool( todo, api.FETCH_CONCURRENCY, async function ( t ) {
				try {
					const patch = await identifyOne( t );
					if ( patch ) { emit( 'update', [ patch ] ); }
				} catch ( e ) { /* still a local pick; Source asks about it */ }
				progress.done += 1;
			} );
			identifying.value = fetchingBatch.value = false;
		}

		async function identifyOne( t ) {
			const res = await api.fetchRemote( t.url );
			if ( res.kind !== 'item' ) { return null; }
			const source = api.buildFetchedSource( res.metadata );
			if ( source.sourceId !== 'flickr' || source.license === 'unsure' ) { return null; }
			// With no copy to compare against, the name is all there is to go on.
			if ( !flickr.wasRefused( res ) && await flickr.samePicture( t.file, res.blob ) === false ) { return null; }
			return {
				id: t.id, kind: 'url', ownBytes: true, source: source, sourceUrl: source.url || t.url,
				onWiki: await flickr.filesShowing( res.metadata ),
				small: flickr.stillSmall( await api.imageSizeOf( t.file ), flickr.smallCopyFrom( res.metadata ) ),
				name: res.metadata.title || t.file.name, exif: api.exifFromMetadata( res.metadata ),
				stashExt: extOf( t.file.name )
			};
		}

		// The original of a photo already queued from its link.
		async function replaceSmall( queued, shell ) {
			const file = localFiles.get( shell.id );
			const small = flickr.stillSmall( await api.imageSizeOf( file ), queued.small );
			localFiles.set( queued.id, file );
			emit( 'update', [ {
				id: queued.id, ownBytes: true, stashExt: extOf( shell.name ), small: small, original: null,
				filekey: null, duplicateOf: null, duplicateArchiveOf: null, stashState: 'queued'
			} ] );
			removeOne( shell.id );
		}

		// Downscale-during-decode preview, patched onto the row when ready. Never
		// blocks the queue: a file that can't be previewed locally just stays
		// thumbless until its stash thumb arrives (see startStash).
		function attachPreview( id, blob ) {
			api.makeThumbDataUrl( blob ).then( function ( dataUrl ) {
				if ( dataUrl ) { emit( 'update', [ { id: id, thumb: dataUrl } ] ); }
			} );
		}
		function onPick( e ) { addLocalFiles( e.target.files ); e.target.value = ''; }
		function onDrop( e ) {
			dragOver.value = false;
			if ( e.dataTransfer && e.dataTransfer.files ) { addLocalFiles( e.dataTransfer.files ); }
		}
		// Is this link already in the batch? Nothing downstream catches it: the
		// stash's `duplicate` warning compares a photo against files already ON
		// the wiki, never against its own batch, so two records of one photo
		// would both go green and travel all the way to publish as two separate
		// uploads. Returns the message to show, or '' when the link is new.
		//
		// `canonical` is the SourceUrl the backend resolved the paste to, passed
		// on the second call once the fetch is back — the same photo has more
		// than one paste-able address (a short link, an album-scoped link), and
		// only the resolved one makes those comparable.
		function duplicateMessage( url, canonical ) {
			if ( props.pendingAlbum && api.sameRemoteUrl( props.pendingAlbum.url, url ) ) {
				return 'That album is already waiting below.';
			}
			const seen = ( f, u ) => api.sameRemoteUrl( f.sourceUrl, u ) ||
				( !!f.source && api.sameRemoteUrl( f.source.url, u ) );
			const hit = props.files.find( ( f ) => seen( f, url ) || ( canonical && seen( f, canonical ) ) );
			if ( !hit ) { return ''; }
			return hit.name ?
				'That photo is already in the queue, as “' + hit.name + '”.' :
				'That photo is already in the queue.';
		}

		function submitUrl() {
			const url = urlDraft.value.trim();
			if ( !url || fetchingUrl.value ) { return; }
			// Before the fetch: an exact re-paste costs nothing to refuse, and the
			// draft stays put so the user can see what they pasted.
			const clash = duplicateMessage( url );
			if ( clash ) { urlError.value = clash; return; }
			// With no slots left there's nothing a link could usefully do — a single
			// photo has nowhere to go, and an album would open a cull grid that can't
			// select anything. Refuse before spending the fetch. Above zero we let it
			// through either way: Cull caps the selection to whatever's left.
			if ( props.remaining <= 0 ) {
				urlError.value = 'You’ve reached the limit of ' + api.MAX_QUEUE + ' photos for one upload. Publish these first.';
				return;
			}
			urlDraft.value = '';
			urlError.value = '';
			rejected.value = [];
			reviewing.value = false;
			fetchingUrl.value = true;
			api.fetchRemote( url ).then( function ( result ) {
				fetchingUrl.value = false;
				if ( result.kind === 'collection' && props.embedded ) {
					// Same refusal as a handed-over album, for the same reason.
					urlError.value = 'That’s an album or category. Link to each photo on its own instead.';
					return;
				}
				if ( result.kind === 'collection' ) {
					if ( !result.items.length ) {
						urlError.value = 'No photos found at that link.';
						return;
					}
					// One album at a time: adding it REPLACES whatever is pending, and
					// only one album card is ever rendered, so a second paste used to
					// discard the first one's candidate list with nothing said. (The
					// pre-fetch duplicate check only catches a re-paste of the SAME
					// album.) Refuse instead and name the exit.
					if ( props.pendingAlbum ) {
						urlError.value = 'You can import one album at a time. Pick from the one waiting below first, ' +
							'or remove it, then paste this one.';
						return;
					}
					emit( 'add-album', { url: url, candidates: result.items } );
					return;
				}
				urlError.value = queueFetched( url, result, null );
			} ).catch( function ( err ) {
				fetchingUrl.value = false;
				urlError.value = String( ( err && err.message ) || err );
			} );
		}

		// A fetched single photo onto the queue, for a pasted link and a handed-over
		// one alike. Returns why it was refused, or '' once it has queued.
		//
		// `batch` collects the addresses queued earlier in the same synchronous run
		// (null for a lone paste). props.files only catches up when main
		// re-renders, so without it two handed-over links resolving to one photo
		// would both get past duplicateMessage.
		function queueFetched( url, result, batch ) {
			const meta   = result.metadata;
			const source = api.buildFetchedSource( meta );
			// Second duplicate pass, now against the canonical URL the backend
			// resolved this paste to — the pre-fetch check only saw the raw text.
			const dupe = duplicateMessage( url, source.url );
			if ( dupe ) { return dupe; }
			if ( batch && batch.some( ( seen ) =>
				api.sameRemoteUrl( seen, url ) || api.sameRemoteUrl( seen, source.url ) ) ) {
				return 'That photo is already in the queue.';
			}
			// Same pre-flight as a local pick — the fetched blob carries the size.
			if ( source.sourceId === 'youtube' ) {
				return 'We can’t take an image from a video for you. Save the part you want as a screenshot, then ' +
					( props.embedded ? 'close this and upload the file.' : 'drop the file here. We’ll ask for this link on the next step.' );
			}
			if ( flickr.wasRefused( result ) ) {
				return 'Flickr won’t send us this photo. Download it from Flickr, then ' +
					( props.embedded ? 'close this and upload the file.' : 'drop the file here. We’ll fill in its licence and credit.' );
			}
			const bad = api.validateUpload( {
				name: meta.suggestedFileName || meta.title || url,
				size: result.blob.size,
				type: result.blob.type
			} );
			if ( bad ) { return bad.message; }
			const id = guid();
			localFiles.set( id, result.blob );
			emit( 'add-files', [ {
				id:         id,
				kind:       'url',
				name:       meta.title || meta.suggestedFileName || url,
				thumb:      null,
				exif:       api.exifFromMetadata( meta ),
				source:     source,
				sourceUrl:  url,
				small:      flickr.smallCopyFrom( meta ),
				stashExt:   api.extFromFilename( meta.suggestedFileName || url ),
				stashState: 'queued'
			} ] );
			if ( batch ) { batch.push( url, source.url ); }
			attachPreview( id, result.blob );
			checks.push( flickr.filesShowing( meta ).then( function ( titles ) {
				if ( titles.length ) { emit( 'update', [ { id: id, onWiki: titles } ] ); }
			} ) );
			return '';
		}

		// ── Handed-over links (?iw-url=, see api.readHandover) ───────────────
		// The pasted-link path, for a list that arrived with the mount. Every
		// refusal lands in `rejected`, the one surface both modes render: an
		// embedded run has no link box to hang an error under, and a handed-over
		// photo that vanished without a word is exactly what to avoid.
		//
		// Fetched a few at a time, queued in the order given — queue order is
		// title order, so the NN sequence follows the list the other site sent.
		async function addRemoteUrls( urls ) {
			reviewing.value = false;
			rejected.value = [];
			const todo = [];
			urls.forEach( ( url ) => {
				const refusal = api.handoverRefusal( url ) || duplicateMessage( url );
				if ( refusal ) {
					rejected.value.push( { name: url, message: refusal } );
				} else if ( todo.length >= props.remaining ) {
					rejected.value.push( { name: url, message: 'over the ' + api.MAX_QUEUE + '-photo limit for one upload' } );
				} else {
					todo.push( url );
				}
			} );
			if ( !todo.length ) { return; }

			progress.total = todo.length;
			progress.done  = 0;
			fetchingBatch.value = true;
			const results = await api.runPool( todo, api.FETCH_CONCURRENCY, async function ( url ) {
				try {
					return await api.fetchRemote( url );
				} catch ( err ) {
					return { error: String( ( err && err.message ) || err ) };
				} finally {
					progress.done += 1;
				}
			} );
			fetchingBatch.value = false;

			const batch = [];
			todo.forEach( ( url, i ) => {
				const r = results[ i ] || { error: 'Couldn’t fetch the photo.' };
				let refusal;
				if ( r.error ) {
					refusal = r.error;
				} else if ( r.kind === 'collection' ) {
					// Handed-over links are single photos by agreement, and an embedded
					// run has no Cull stage to triage a set in.
					refusal = 'That’s an album or category. Link to each photo on its own instead.';
				} else {
					refusal = queueFetched( url, r, batch );
				}
				if ( refusal ) { rejected.value.push( { name: url, message: refusal } ); }
			} );
		}
		function removeOne( id ) {
			// Thumbs are data URLs or remote stash URLs now, never object URLs, so
			// there is nothing to revoke here.
			localFiles.delete( id );
			reviewing.value = false;
			emit( 'remove', id );
		}

		// ── Batch stash (inline) ─────────────────────────────────────────────
		// A local pick and a fetched URL both land here once queued — the
		// difference is only which extension source to use below (a File's own
		// name vs. the backend's suggested filename, stashed on the record as
		// stashExt since the URL's display name may not carry one).
		function pendingLocal() {
			return props.files.filter( ( f ) =>
				( f.kind === 'file' || f.kind === 'url' ) &&
				f.stashState !== 'stashed' &&
				f.stashState !== 'duplicate' &&
				f.stashState !== 'duplicate-archive' &&
				f.stashState !== 'rejected' &&
				localFiles.has( f.id )
			);
		}

		async function startStash() {
			const pending = pendingLocal();
			if ( !pending.length ) { finishStash(); return; }
			cancelRequested = false;
			reviewing.value = false;
			progress.total  = pending.length;
			progress.done   = 0;
			uploading.value = true;

			// Up to api.CONCURRENCY files stashing at once (was one-at-a-time). Each
			// worker owns two dependent round-trips — stash, then stashimageinfo for a
			// local pick's EXIF — which stay sequential WITHIN the worker; the pool
			// parallelises ACROSS files. Every path emits its own inline row update,
			// so completions arriving out of order is fine. Cancel stops scheduling
			// new files; in-flight ones settle.
			await api.runPool( pending, api.CONCURRENCY, async function ( rec ) {
				if ( cancelRequested ) { return; }
				emit( 'update', [ { id: rec.id, stashState: 'stashing' } ] );
				try {
					const ext = rec.kind === 'url' ? rec.stashExt : extOf( rec.name );
					const r = await api.stashFile( localFiles.get( rec.id ), ext );
					// duplicate (live) and duplicate-archive (deleted) are distinct
					// blocking states; a clean stash is 'stashed'. r.duplicateArchive
					// may be '' (revdeleted match), so test for non-null, not truthy.
					const isArchive = r.duplicateArchive !== null && r.duplicateArchive !== undefined;
					const state = r.duplicates ? 'duplicate' : ( isArchive ? 'duplicate-archive' : 'stashed' );
					emit( 'update', [ {
						id: rec.id, filekey: r.filekey,
						duplicateOf: r.duplicates || null,
						duplicateArchiveOf: isArchive ? ( r.duplicateArchive || null ) : null,
						stashState: state
					} ] );
					if ( r.filekey ) { localFiles.delete( rec.id ); }
					// Tier two: no local preview landed (no createImageBitmap, or an
					// image type it wouldn't decode), so use the server's thumb of the
					// copy it now holds — the same fallback UploadWizard's getThumbnail
					// makes. Read the LIVE record: the preview patches in asynchronously,
					// so `rec` is a stale snapshot.
					const live = props.files.find( ( f ) => f.id === rec.id );
					if ( r.filekey && live && !live.thumb ) {
						api.stashThumbUrls( [ r.filekey ] ).then( function ( map ) {
							if ( map[ r.filekey ] ) {
								emit( 'update', [ { id: rec.id, thumb: map[ r.filekey ] } ] );
							}
						} );
					}
					// A URL's exif already came from the source site's own metadata
					// (set when it was added) — authoritative, so it's not re-derived
					// from the re-uploaded stash copy the way a local pick's is.
					// `ownBytes` is both: Flickr's date and place, the camera's heading.
					if ( rec.kind === 'file' || rec.ownBytes ) {
						try {
							const info = await api.stashImageInfo( r.filekey );
							const geo  = api.extractGeo( info );
							// The size lets Source tell a saved preview from its original.
							emit( 'update', [ {
								id: rec.id, exif: rec.ownBytes ? flickr.mergeExif( rec.exif, geo ) : geo,
								size: info && info.width ? { width: info.width, height: info.height } : null
							} ] );
						} catch ( e ) { /* metadata best-effort */ }
					}
				} catch ( err ) {
					// Three outcomes, because they need three different offers:
					//  • permanent — a verification/content failure (a .jpg that is really
					//    a video): retrying can't fix it, so 'rejected' (must be removed).
					//  • authLost  — the session lapsed mid-batch. The bytes are fine and
					//    still held in localFiles, so this is recoverable; it just isn't
					//    recoverable by retrying NOW. 'auth' keeps the photo and the retry
					//    button, and blocks "remove & continue" from binning good work.
					//  • otherwise — a genuine transient error, retryable as before.
					const state = ( err && err.permanent ) ? 'rejected' :
						( ( err && err.authLost ) ? 'auth' : 'error' );
					emit( 'update', [ { id: rec.id, stashState: state, error: String( ( err && err.message ) || err ) } ] );
				}
				progress.done += 1;
			}, () => cancelRequested );

			// An embedded run shows this stage only if there's something to say.
			if ( props.embedded ) { await Promise.all( checks ); }
			uploading.value = false;
			if ( cancelRequested ) { return; }
			finishStash();
		}

		function cancelStash() { cancelRequested = true; }

		function finishStash() {
			if ( errorFiles.value.length || duplicateFiles.value.length ||
				archiveFiles.value.length || unusableFiles.value.length ||
				authLostFiles.value.length ||
				// Pre-flight refusals never reach the stash, so none of the lists
				// above sees them. In an EMBEDDED run this stage is only on screen
				// when it holds, so a refused photo would vanish without a word and
				// a wholly-refused drop would walk the user to an empty Finish.
				//
				// Embedded only: the full wizard already shows the message from the
				// moment of the drop, so holding there would be a second click for
				// something already read.
				( props.embedded && ( rejected.value.length || onWikiFiles.value.length ) ) ) {
				reviewing.value = true;
			} else {
				emit( 'continue' );
			}
		}

		function proceedFromReview() {
			if ( !canProceed.value ) { return; }
			errorFiles.value.slice().forEach( ( f ) => removeOne( f.id ) );
			// The refusals have been read and acted on; clearing them stops the list
			// reappearing (and re-holding the gate) if the user steps Back here later.
			rejected.value = [];
			emit( 'continue' );
		}

		// ── Embedded entry (in-place) ────────────────────────────────────────
		// The files arrived with the mount, so take them through exactly the path
		// a local pick takes — pre-flight, preview, queue — and start the stash
		// straight away. The user never sees this stage unless something needs
		// saying: finishStash emits `continue` when the batch is clean, and shows
		// the duplicate / oversize / signed-out surfaces above when it isn't.
		//
		// Handed-over links take the same route, one fetch earlier. They are taken
		// exactly once: main is told straight away, so stepping Back onto this stage
		// in the full wizard doesn't fetch and queue them all a second time.
		onMounted( function () {
			if ( props.incomingUrls.length ) {
				const urls = props.incomingUrls.slice();
				emit( 'incoming-taken' );
				addRemoteUrls( urls ).then( function () {
					// The full wizard shows the queue and waits for Continue, as it
					// would after a paste. An embedded run has no Continue to press.
					if ( props.embedded ) { nextTick( startStash ); }
				} );
				return;
			}
			// Opened to take a link: the box is the only thing to do here.
			if ( props.linkEntry && urlInput.value ) {
				urlInput.value.focus();
				return;
			}
			if ( !props.embedded || !props.incoming.length ) { return; }
			// After the add has been applied, so pendingLocal() can see the rows.
			addLocalFiles( props.incoming ).then( () => nextTick( startStash ) );
		} );

		// Opened in a NEW TAB (see the template) — never navigated to in this one.
		// The queue lives in memory and the picked Files are unrecoverable across a
		// page load, so sending this tab to the login form would destroy exactly the
		// work we're trying to save.
		const loginUrl = computed( () => pageUrl( 'Special:UserLogin' ) );

		return {
			urlDraft, urlInput, dragOver, uploading, reviewing, fetchingUrl, fetchingBatch, urlError, rejected, progress,
			canContinue, errorFiles, duplicateFiles, archiveFiles, unusableFiles, canProceed,
			authLostFiles, stashedFiles, loginUrl, identifying, smallCount, onWikiFiles,
			stateLabel, chipStatus,
			onPick, onDrop, submitUrl, addRemoteUrls, removeOne, startStash, cancelStash, proceedFromReview, pageUrl,
			cdxIconUpload, cdxIconTrash, cdxIconLink
		};
	}
} );
</script>
