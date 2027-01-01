<template>
	<div class="iw-root">
		<!-- Entry gate. Resolved once, before anything droppable renders, so a
		     refusal costs the user nothing. `access === null` is the brief
		     in-flight moment; showing the drop zone during it would let a fast
		     drop slip past the gate, so we render a placeholder instead. -->
		<div v-if="access === null" class="iw-card iw-card--checking">
			<cdx-progress-bar :aria-label="'Checking permissions'" inline></cdx-progress-bar>
		</div>

		<div v-else-if="!access.ok" class="iw-card">
			<auth-gate :access="access"></auth-gate>
		</div>

		<div v-else class="iw-card">
			<!-- Stepper (inline, presentational — mirrors AB inlining its hero bar) -->
			<ol class="iw-stepper">
				<li
					v-for="( s, i ) in stepperStages"
					:key="s"
					class="iw-stepper__step"
					:class="{
						'iw-stepper__step--active': s === stage,
						'iw-stepper__step--done': i < activeIndex
					}"
				>
					<span class="iw-stepper__dot">{{ i + 1 }}</span>
					<span class="iw-stepper__label">{{ STAGE_LABELS[ s ] }}</span>
				</li>
			</ol>

			<cdx-button v-if="showBack" weight="quiet" class="iw-back" @click="goBack">‹ Back</cdx-button>

			<!-- Stage router: props down, intents up. Main owns all state.
			     Cull is kept-alive so its selection and already-stashed keepers
			     survive Back nav (keyed by album URL, capped at one instance);
			     every other stage mounts fresh on each entry as before. -->
			<keep-alive include="ImageWizardCullStage" :max="1">
				<upload-stage
					v-if="stage === 'upload'"
					:files="files"
					:remaining="remainingSlots"
					:pending-album="pendingAlbum"
					:embedded="inplace"
					:link-entry="linkEntry"
					:incoming="initialFiles"
					:incoming-urls="handoverUrls"
					@incoming-taken="handoverUrls = []"
					@add-files="addFiles"
					@update="patchFiles"
					@add-album="addAlbum"
					@remove-album="removeAlbum"
					@remove="removeFile"
					@continue="goFromUpload"
				></upload-stage>

				<cull-stage
					v-else-if="stage === 'cull' && pendingAlbum"
					:key="pendingAlbum.key"
					:candidates="pendingAlbum.candidates"
					:remaining="remainingSlots"
					:dropped="droppedUrls"
					@confirm="confirmCull"
				></cull-stage>

				<source-stage
					v-else-if="stage === 'source'"
					:files="files"
					@apply="applySource"
					@patch-files="patchFiles"
					@continue="goFromSource"
				></source-stage>

				<subject-stage
					v-else-if="stage === 'subject'"
					:files="inplace ? files : taggableFiles"
					@apply="applySubject"
					@remove="removeFiles"
					@continue="push( 'details' )"
				></subject-stage>

				<details-stage
					v-else-if="stage === 'details'"
					:files="files"
					:subject-label="subjectRevealed ? '' : subjectLabel"
					:locations="subjectRevealed ? null : locations"
					@apply="applyDetails"
					@apply-subject="applySubject"
					@commit="applyAllocations"
					@reveal-subject="revealSubject"
					@set-location="applyLocation"
					@remove="removeFiles"
					@continue="push( 'finish' )"
				></details-stage>

				<finish-stage
					v-else-if="stage === 'finish'"
					:files="files"
					:skipped="[]"
					:mode="mode"
					@published="( r ) => $emit( 'published', r )"
					@close="$emit( 'close' )"
					@reset="reset"
				></finish-stage>
			</keep-alive>
		</div>
	</div>
</template>

<script>
const { defineComponent, ref, computed, watch, onBeforeUnmount, onMounted } = require( 'vue' );
const { CdxButton, CdxProgressBar } = require( '@wikimedia/codex' );
const AuthGate     = require( './image-wizard-auth-gate.vue' );
const UploadStage  = require( './image-wizard-upload-stage.vue' );
const CullStage    = require( './image-wizard-cull-stage.vue' );
const SourceStage  = require( './image-wizard-source-stage.vue' );
const SubjectStage = require( './image-wizard-subject-stage.vue' );
const DetailsStage = require( './image-wizard-details-stage.vue' );
const FinishStage  = require( './image-wizard-finish-stage.vue' );
const api          = require( './image-wizard-api.js' );
const flickr       = require( './image-wizard-flickr.js' );

const STAGE_ORDER  = [ 'upload', 'cull', 'source', 'subject', 'details', 'finish' ];
const STAGE_LABELS = {
	upload: 'Upload', cull: 'Cull', source: 'Source',
	subject: 'Subject', details: 'Details', finish: 'Finish',
};

// The in-place journey (a photo dropped on an article) skips four of those. The
// article IS the upload step, so there is no upload screen and — with no link
// box — no album and no cull; the page the photo was dropped on IS the answer
// to Subject. Upload still RUNS (every photo is stashed, deduped and EXIF-read
// exactly as before), it just has nothing to ask, so it stays off the stepper
// unless it has a problem to report. Subject appears only if the user says the
// photo isn't of this page after all.
const INPLACE_ORDER         = [ 'source', 'details', 'finish' ];
const INPLACE_ORDER_SUBJECT = [ 'source', 'subject', 'details', 'finish' ];

// A Matomo event, queued until matomo.js loads.
function countStep( action, name ) {
	( window._paq = window._paq || [] ).push( [ 'trackEvent', 'Image wizard', action, name ] );
}

let uid = 0;
function nextId( prefix ) {
	uid += 1;
	return prefix + '-' + Date.now() + '-' + uid;
}

module.exports = exports = defineComponent( {
	name: 'ImageWizardMain',
	components: { CdxButton, CdxProgressBar, AuthGate, UploadStage, CullStage, SourceStage, SubjectStage, DetailsStage, FinishStage },

	props: {
		// 'full' — the wizard's own page. 'inplace' — opened over an article by
		// the trigger gadget, with the files already picked and the subject known.
		mode:          { type: String, default: 'full' },
		// Files handed in by the in-place trigger (drop or picker), passed
		// straight through to Upload, which owns every stash path there is.
		initialFiles:  { type: Array, default: function () { return []; } },
		// Source links handed over by another site (?iw-url=), for either mode.
		// Upload fetches them the way it fetches a pasted link.
		initialUrls:   { type: Array, default: function () { return []; } },
		// In place, opened from the upload button's "From link" item: Upload shows
		// its link box instead of starting on files already picked.
		linkEntry:     { type: Boolean, default: false },
		// The subject the page implies, in the Subject stage's own shape.
		presetSubject: { type: Object, default: null },
		// The parks this ride has been at, when more than one — for Details'
		// "where was this taken?" selector. null when the ride never moved.
		locations:     { type: Array, default: null },
		// Its display name, for Details' "this isn't a photo of X" escape.
		subjectLabel:  { type: String, default: '' }
	},

	emits: [ 'dirty', 'published', 'close' ],

	setup( props, { emit } ) {

		const inplace = computed( () => props.mode === 'inplace' );

		// ── Entry gate ──────────────────────────────────────────────────────
		// null while in flight; then { ok, loggedIn, name, missing, block }. The
		// wall itself is settled policy (anons can't edit, and upload requires
		// edit) — what matters here is that it lands BEFORE the drop zone exists,
		// so nobody sinks a file pick into a flow that was never going to accept
		// it. Fails open (see api.checkUploadAccess); the write path is guarded
		// independently by `assert: 'user'`.
		const access = ref( null );
		onMounted( () => {
			api.checkUploadAccess().then( ( a ) => { access.value = a; } );
		} );

		// ── Navigation ──────────────────────────────────────────────────────
		// Cull is a checkpoint on this flat stack: confirming keeps the album
		// pending (the source of truth) and tags committed photos `fromAlbum`;
		// goBack un-commits those. So going back TO Cull re-renders the grid and
		// going back PAST it restores the album, not a spray of loose photos.
		// Cull is <keep-alive>d (keyed by album), so stepping back onto it
		// restores the selection and the keepers it already stashed.
		const stageStack  = ref( [ 'upload' ] );
		const stage       = computed( () => stageStack.value[ stageStack.value.length - 1 ] );

		// Whether the user has said the photo isn't of this page after all, which
		// puts the Subject stage back into an in-place run (and onto its stepper).
		const subjectRevealed = ref( false );

		const stepperStages = computed( () => {
			if ( !inplace.value ) { return STAGE_ORDER; }
			return subjectRevealed.value ? INPLACE_ORDER_SUBJECT : INPLACE_ORDER;
		} );
		// -1 while an in-place run is preparing its files: Upload is not on that
		// stepper, so nothing is highlighted rather than the wrong thing.
		const activeIndex = computed( () => stepperStages.value.indexOf( stage.value ) );

		// Matomo's funnel: each stage a run reaches, once, so stepping back and
		// forth counts it once. reset() starts a new run.
		const reachedStages = new Set();
		watch( stage, ( s ) => {
			if ( reachedStages.has( s ) ) { return; }
			reachedStages.add( s );
			countStep( inplace.value ? 'Stage (in place)' : 'Stage', STAGE_LABELS[ s ] );
		}, { immediate: true } );
		watch( access, ( a ) => {
			if ( a && !a.ok ) {
				countStep( 'Turned away', !a.loggedIn ? 'Not logged in' : a.block ? 'Blocked' : 'Missing rights' );
			}
		} );

		function push( s ) {
			stageStack.value = [ ...stageStack.value, s ];
		}
		function goBack() {
			if ( stageStack.value.length > 1 ) {
				// Cull is a checkpoint: its committed photos live in `files` only
				// while we're PAST cull. Stepping back onto cull un-commits them so
				// the stage re-renders from the still-pending album (which is no
				// longer nulled on confirm) instead of a blank card — and a
				// re-confirm can't double-add them.
				const target = stageStack.value[ stageStack.value.length - 2 ];
				if ( target === 'cull' ) {
					files.value.forEach( ( f ) => {
						if ( f.fromAlbum && f.sourceUrl ) { albumWork.set( f.sourceUrl, f ); }
					} );
					files.value = files.value.filter( ( f ) => !f.fromAlbum );
				}
				stageStack.value = stageStack.value.slice( 0, -1 );
			}
		}

		// ── File model ──────────────────────────────────────────────────────
		// A queued photo record. Every photo is STASHED at the Upload step, so
		// the record carries the stash `filekey` (not a long-lived Blob) plus the
		// server-parsed exif and any duplicate hit:
		//   local file    -> stashed directly on add
		//   single URL    -> fetched via /imagefetch and queued the same way as a
		//                    local pick (Upload stage owns both stash loops);
		//                    source/exif come from the fetch metadata, not EXIF
		//   album/category-> Cull stage owns its own fetch+stash loop over the
		//                    kept candidates and hands back fully-resolved records
		// URL-sourced photos (single or via Cull) skip the Source stage entirely —
		// licence/author/source are inherited from the fetch, not asked.
		// Shape: { id, kind, name, thumb, exif:{gps,date}|null, filekey?,
		//          duplicateOf?, stashState:'stashing'|'stashed'|'duplicate'|'error',
		//          sourceUrl?, source?, subject?, details?,
		//          size?:{width,height}, original? (Source's full-size swap),
		//          small? (image-wizard-flickr.js), ownBytes? (a sourced photo
		//          publishing the uploader's own file) }
		const files        = ref( [] );
		const pendingAlbum = ref( null ); // { url, candidates:[{url,title,thumbUrl}] } | null

		// Album records un-committed by Back onto Cull, by source URL. A
		// re-confirm builds fresh records, and without this they came back with
		// no subject or details: dropping a few bad photos lost the tags on all
		// the rest. Held until the album itself goes.
		const albumWork = new Map();

		// Album photos removed after Cull, by source URL. Cull still holds them as
		// picked, so without this a Back onto it and Continue added them again.
		const droppedUrls = ref( [] );

		// Free slots under the api.MAX_QUEUE ceiling. Every entry point counts
		// against the same number, so an album commit and a local drop can't each
		// spend the budget independently. Handed to Upload and Cull so they can
		// refuse the overflow BEFORE any bytes are fetched or stashed; the guards
		// in addFiles/confirmCull below are the backstop, not the primary check.
		const remainingSlots = computed( () => Math.max( 0, api.MAX_QUEUE - files.value.length ) );

		// Handed-over links, until Upload takes them. Held here rather than read
		// off the prop each time Upload mounts, because Upload mounts again on
		// every Back onto it (and on reset) and must not import them twice.
		const handoverUrls = ref( props.initialUrls.slice() );

		function addFiles( items ) {
			// items: full-ish records from the Upload stage (it owns the stash and
			// generates a stable id so it can patch each as the stash resolves).
			const mapped = items.slice( 0, remainingSlots.value ).map( ( it ) => Object.assign(
				{ id: it.id || nextId( 'f' ), kind: 'file', exif: null },
				it,
				// In place, the subject is settled before the file arrives: it is
				// the page the photo was dropped on. Stamped per photo (a copy
				// each, so a later per-photo edit can't leak across the batch)
				// rather than held apart, so everything downstream — the title
				// stem, the caption, the category, the edge itself — reads it from
				// exactly where the Subject stage would have put it.
				presetFor(),
				entryStamp()
			) );
			files.value = [ ...files.value, ...mapped ];
		}

		// A trigger that nominated a former location (the gallery's per-location
		// upload button) has it applied here, as the subject is stamped. Pushing
		// it from Details on mount lost a race with that stage's own mount-time
		// subject sync, which wrote the current park straight back.
		function presetFor() {
			if ( !props.presetSubject ) { return {}; }
			const nominated = ( props.locations || [] ).find( ( l ) => l && l.isDefault && !l.present );
			return { subject: nominated ?
				withLocation( props.presetSubject, nominated ) :
				Object.assign( {}, props.presetSubject ) };
		}

		// Which entry point this photo came in through, stamped per record for the
		// same reason the subject is: by publish time (api.uploadTags) there is no
		// wizard instance left to ask, only the record. Only the in-place journey
		// marks itself — an unmarked photo came through the full wizard, which is
		// the ordinary case and needs no tag of its own.
		function entryStamp() {
			return inplace.value ? { inplace: true } : {};
		}

		function patchFiles( updates ) {
			// updates: [{ id, ...partial }] — shallow-merge stash results (filekey,
			// exif, duplicateOf, stashState) onto the matching record.
			const patch = new Map( updates.map( ( u ) => [ u.id, u ] ) );
			files.value = files.value.map( ( f ) => (
				patch.has( f.id ) ? Object.assign( {}, f, patch.get( f.id ) ) : f
			) );
		}

		function addAlbum( payload ) {
			// payload: { url, candidates:[{ url, title, thumbUrl }] } — the raw
			// /imagefetch collection response, no bytes fetched yet.
			// `key` identifies this ADD, not this URL: it's what keep-alive caches
			// the Cull instance under. Keying by url instead would make a re-paste
			// of the same album restore the previous visit's cached instance —
			// its old selection AND its spent filekeys — instead of a fresh grid.
			pendingAlbum.value = Object.assign( { key: nextId( 'album' ) }, payload );
			albumWork.clear();
			droppedUrls.value = [];
		}

		function removeFile( id ) {
			files.value = files.value.filter( ( f ) => f.id !== id );
		}
		// From Subject or Details. An album photo keeps its work in case it is
		// picked again on Cull.
		function removeFiles( ids ) {
			const gone = new Set( ids );
			const dropped = [];
			files.value.forEach( ( f ) => {
				if ( !gone.has( f.id ) || !f.fromAlbum || !f.sourceUrl ) { return; }
				albumWork.set( f.sourceUrl, f );
				dropped.push( f.sourceUrl );
			} );
			if ( dropped.length ) { droppedUrls.value = [ ...droppedUrls.value, ...dropped ]; }
			files.value = files.value.filter( ( f ) => !gone.has( f.id ) );
		}
		function removeAlbum() {
			pendingAlbum.value = null;
			albumWork.clear();
			droppedUrls.value = [];
		}

		// Source only asks about LOCAL picks — URL/album photos carry their own
		// source. So route past Source entirely when nothing local needs it,
		// rather than entering it and bouncing straight out (which broke Back:
		// popping to an auto-forwarding Source just sprang forward again).
		// Photos a source sent us small copies of stop here too, to take the
		// originals; one already added keeps the stage, so Back can return to it.
		const needsSource = computed( () => files.value.some( ( f ) => f.kind === 'file' || f.small ) );

		function pushAfterSource() {
			// In place there is nothing to ask: every photo already carries the
			// page's own subject — including the unsure-source ones, which the full
			// wizard deliberately leaves untagged to save the user effort. Here the
			// tag costs nobody anything and makes the provisional photo far easier
			// to triage, so it keeps it.
			if ( inplace.value ) { push( 'details' ); return; }
			push( taggableFiles.value.length ? 'subject' : 'details' );
		}

		// "This isn't a photo of X" — the escape hatch from a preset subject. Only
		// reachable from Details, and it opens the ordinary Subject stage, so the
		// correction is made with the full cascade rather than a cut-down one.
		function revealSubject() {
			subjectRevealed.value = true;
			push( 'subject' );
		}

		// The Details location selector re-points which park these photos were
		// taken at. Two fields move, and differ on purpose:
		//   * subject.park — where the photo is filed (the gallery groups on it);
		//   * the ride's display NAME — the name it bore then, which drives the
		//     FILE TITLE. Its PAGE is untouched, so the attraction edge still
		//     links the current article with no redirect.
		// Applied to the whole batch: a single drop is one visit.
		function withLocation( subject, loc ) {
			const s = Object.assign( {}, subject );
			s.park = loc.park || null;
			s.parkNone = !!loc.parkNone;
			// A photo records a park OR a showman, never both — so the operator
			// moves with the location, cleared by a former-park stint and
			// restored by switching back to the current one.
			s.operator = loc.operator || null;
			if ( loc.rideName && Array.isArray( s.rides ) && s.rides.length ) {
				s.rides = s.rides.map( function ( r, i ) {
					return i === 0 ? Object.assign( {}, r, { name: loc.rideName } ) : r;
				} );
			}
			return s;
		}
		function applyLocation( loc ) {
			if ( !loc ) { return; }
			files.value = files.value.map( function ( f ) {
				return Object.assign( {}, f, { subject: withLocation( f.subject, loc ) } );
			} );
		}

		function goFromUpload() {
			if ( pendingAlbum.value ) { push( 'cull' ); return; }
			if ( needsSource.value ) { push( 'source' ); return; }
			pushAfterSource();
		}

		function confirmCull( kept ) {
			// kept: already fetched AND stashed by the Cull stage's own fetch-one/
			// stash-one loop (mirrors Upload's, but Cull owns it — its candidates
			// don't have bytes until a keeper is actually committed). Each carries
			// a filekey, so — like a single pasted link — these skip Source.
			// An album photo whose original was dropped on Upload is already here.
			const have = new Set( files.value.map( ( f ) => flickr.photoIdIn( ( f.source || {} ).url ) ).filter( Boolean ) );
			kept = kept.filter( ( it ) => !have.has( flickr.photoIdIn( ( it.source || {} ).url ) ) );
			const mapped = kept.slice( 0, remainingSlots.value ).map( ( it ) => Object.assign( entryStamp(), {
				id:         nextId( 'a' ),
				kind:       'url',
				name:       it.name,
				thumb:      it.thumb || null,
				exif:       it.exif || { gps: null, date: null },
				sourceUrl:  it.sourceUrl || null,
				source:     it.source || { kind: 'unsure', sourceId: 'unknown', source: 'unknown', author: '', license: 'unsure', cards: [ '{{UnknownOrigin}}' ], bypass: true },
				// The extension the bytes were stashed under. `name` here is the
				// source's own title and rarely carries one, so this is what stops
				// a fetched .png publishing as .jpg — see api.extForPhoto.
				stashExt:   it.stashExt || null,
				small:      it.small || null,
				filekey:    it.filekey,
				stashState: 'stashed',
				fromAlbum:  true, // lets goBack un-commit these when re-entering Cull
			} ) ).map( withAlbumWork );
			files.value = [ ...files.value, ...mapped ];
			// Picked again on Cull, so no longer dropped.
			const back = new Set( mapped.map( ( f ) => f.sourceUrl ) );
			droppedUrls.value = droppedUrls.value.filter( ( u ) => !back.has( u ) );
			// pendingAlbum is intentionally kept (not nulled): it's the album's
			// source of truth so Back can re-render Cull as a checkpoint.
			if ( needsSource.value ) { push( 'source' ); return; }
			pushAfterSource();
		}

		// A re-kept photo takes back its id and what was asked about it. Not its
		// allocation: the batch has changed, so Details resolves titles again.
		function withAlbumWork( rec ) {
			const prev = rec.sourceUrl && albumWork.get( rec.sourceUrl );
			if ( !prev ) { return rec; }
			// An original added on Source replaced the copy Cull still holds.
			const bytes = prev.ownBytes ? {
				ownBytes: true, filekey: prev.filekey, stashExt: prev.stashExt, size: prev.size, exif: prev.exif, small: prev.small
			} : {};
			return Object.assign( rec, { id: prev.id, subject: prev.subject, details: prev.details }, bytes );
		}

		// ── Per-stage appliers (merge emitted updates into records by id) ────
		function mergeById( updates, key ) {
			const patch = new Map( updates.map( ( u ) => [ u.id, u[ key ] ] ) );
			files.value = files.value.map( ( f ) => (
				patch.has( f.id ) ? Object.assign( {}, f, { [ key ]: patch.get( f.id ) } ) : f
			) );
		}
		// "It's a logo" is answered on Source but changes what Subject asks and
		// how the file is titled, filed and documented, all of which read only the
		// subject. So the answer is copied onto it here, the one place both meet.
		// Flipping it in the full wizard drops a subject chosen under the other
		// question. In place the subject is the page itself and holds for both.
		function applySource( updates ) {
			mergeById( updates, 'source' );
			const ids = new Set( updates.map( ( u ) => u.id ) );
			files.value = files.value.map( function ( f ) {
				if ( !ids.has( f.id ) ) { return f; }
				const logo = !!( f.source && f.source.kind === 'logo' );
				if ( !!( f.subject && f.subject.logo ) === logo ) { return f; }
				if ( inplace.value ) {
					return Object.assign( {}, f, { subject: Object.assign( {}, f.subject || {}, { logo: logo } ) } );
				}
				return Object.assign( {}, f, { subject: logo ? { logo: true } : undefined } );
			} );
		}
		function applySubject( updates ) { mergeById( updates, 'subject' ); }
		function applyDetails( updates ) { mergeById( updates, 'details' ); }

		// The Details gate resolved every photo's final title; stash each photo's
		// allocation ({ title, stem, ext, auto }) so Finish uploads exactly that,
		// no re-scan. Keyed by id.
		function applyAllocations( allocations ) {
			files.value = files.value.map( ( f ) => (
				allocations[ f.id ] ? Object.assign( {}, f, { allocation: allocations[ f.id ] } ) : f
			) );
		}

		function reset() {
			reachedStages.clear();
			files.value        = [];
			pendingAlbum.value = null;
			albumWork.clear();
			droppedUrls.value  = [];
			stageStack.value   = [ 'upload' ];
		}

		// ── Derived routing ─────────────────────────────────────────────────
		// Unsure-source (and "found but unsure licence") photos skip the Subject
		// step — they carry a bypass flag from the Source stage — and go straight
		// to Details.
		const isBypass = ( f ) => !!( f.source && f.source.bypass === true );
		const bypassFiles   = computed( () => files.value.filter( isBypass ) );
		const taggableFiles = computed( () => files.value.filter( ( f ) => !isBypass( f ) ) );

		function goFromSource() {
			pushAfterSource();
		}

		// In place, Back must never step onto the invisible preparing screen: it
		// has nothing to show, and the dialog's own close is the exit from whatever
		// stage comes first. That first stage is Source for a dropped file, but
		// Details for a handed-over link, which carries its own source.
		const showBack = computed( () =>
			stage.value !== 'upload' && stage.value !== 'finish' &&
			!( inplace.value && stageStack.value[ stageStack.value.length - 2 ] === 'upload' ) );

		// Warn before navigating away once there's work in progress and the user
		// hasn't reached Finish (published) yet. The same condition tells a host
		// dialog whether closing would destroy anything.
		function beforeUnload( e ) { e.preventDefault(); e.returnValue = ''; return ''; }
		watch(
			() => ( files.value.length > 0 || !!pendingAlbum.value ) && stage.value !== 'finish',
			( active ) => {
				emit( 'dirty', active );
				if ( active ) { window.addEventListener( 'beforeunload', beforeUnload ); }
				else { window.removeEventListener( 'beforeunload', beforeUnload ); }
			},
			{ immediate: true }
		);
		onBeforeUnmount( () => window.removeEventListener( 'beforeunload', beforeUnload ) );

		return {
			STAGE_LABELS, stepperStages,
			access, inplace, subjectRevealed,
			stage, activeIndex, showBack,
			files, pendingAlbum, bypassFiles, taggableFiles, remainingSlots, handoverUrls, droppedUrls,
			push, goBack, revealSubject, applyLocation,
			addFiles, patchFiles, addAlbum, removeFile, removeFiles, removeAlbum,
			goFromUpload, confirmCull, goFromSource,
			applySource, applySubject, applyDetails, applyAllocations, reset,
		};
	}
} );
</script>
