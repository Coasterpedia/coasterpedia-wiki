<template>
	<div class="iw-stage iw-stage--cull">
		<div v-if="!stashing && !done" class="iw-stage__head">
			<h2 class="iw-stage__title">Which of these are worth uploading?</h2>
			<p class="iw-stage__sub">Found {{ candidates.length }} photo(s). Pick the ones that belong here, so you only tag those.</p>
		</div>

		<template v-if="!stashing && !done">
			<div class="iw-cull__toolbar">
				<span class="iw-cull__count">{{ selected.size }} of {{ remaining }} selected</span>
				<button type="button" class="iw-linkbtn" @click="selectAll">Select all</button>
				<button type="button" class="iw-linkbtn" @click="selectNone">Select none</button>
			</div>
			<cdx-message v-if="atLimit && candidates.length > selected.size" type="notice" inline>
				<template v-if="remaining > 0">
					That’s the {{ MAX_QUEUE }}-photo limit for one upload. Add these, publish
					them, then paste the album again for the rest.
				</template>
				<template v-else>
					Photos you queued earlier already fill the {{ MAX_QUEUE }}-photo upload
					limit. Publish those first, then paste this album again.
				</template>
			</cdx-message>

			<ul class="iw-cullgrid">
				<li
					v-for="( c, i ) in candidates"
					:key="c.url"
					class="iw-cullgrid__item"
					:class="{
						'iw-cullgrid__item--selected': selected.has( i ),
						'iw-cullgrid__item--blocked': atLimit && !selected.has( i )
					}"
					@click="toggle( i )"
				>
					<img v-if="c.thumbUrl" :src="c.thumbUrl" loading="lazy" class="iw-cullgrid__thumb" alt="">
					<div v-else class="iw-cullgrid__thumb"></div>
					<cdx-icon v-if="selected.has( i )" :icon="cdxIconCheck" class="iw-cullgrid__tick"></cdx-icon>
					<span v-if="c.title" class="iw-cullgrid__caption">{{ c.title }}</span>
				</li>
			</ul>
		</template>

		<template v-if="stashing || done">
			<div v-if="stashing" class="iw-progress">
				<span class="iw-progress__text">Fetching {{ progress.done }} of {{ progress.total }}…</span>
				<cdx-progress-bar :aria-label="'Fetching from source'" inline></cdx-progress-bar>
			</div>
			<ul class="iw-queue__list">
				<li v-for="r in results" :key="r.candidate.url" class="iw-queue__item">
					<img v-if="r.thumb" :src="r.thumb" class="iw-queue__thumb" alt="">
					<span class="iw-queue__name">{{ r.candidate.title || r.candidate.url }}</span>
					<cdx-info-chip :status="rowStatus( r )">
						{{ rowLabel( r ) }}
					</cdx-info-chip>
				</li>
			</ul>
			<cdx-message v-if="done && failedCount" type="warning" inline>
				We couldn't fetch {{ failedCount }} photo(s). Retry, or press Continue to skip them.
			</cdx-message>
			<cdx-message v-if="done && duplicates.length" type="warning" inline>
				<p>Already on the wiki, so we’ll skip these:</p>
				<ul class="iw-dupe-list">
					<li v-for="r in duplicates" :key="r.candidate.url">
						{{ r.candidate.title || r.candidate.url }} →
						<template v-for="( dup, i ) in ( r.duplicateOf || [] )" :key="dup">
							<a :href="pageUrl( 'File:' + dup )" target="_blank" rel="noopener">{{ dup }}</a><span v-if="i < r.duplicateOf.length - 1">, </span>
						</template>
					</li>
				</ul>
			</cdx-message>
			<cdx-message v-if="done && repeats.length" type="warning" inline>
				<p>{{ repeats.length === 1 ? 'This photo is already on the wiki. Leave it out if you don’t need it twice.' : 'These photos are already on the wiki. Leave out any you don’t need twice.' }} A crop or another version is fine to keep.</p>
				<ul class="iw-dupe-list">
					<li v-for="r in repeats" :key="r.candidate.url">
						{{ r.candidate.title || r.candidate.url }} →
						<template v-for="( t, i ) in r.onWiki" :key="t">
							<a :href="pageUrl( 'File:' + t )" target="_blank" rel="noopener">{{ t }}</a><span v-if="i < r.onWiki.length - 1">, </span>
						</template>
						<button type="button" class="iw-linkbtn" :aria-label="'Leave out ' + ( r.candidate.title || r.candidate.url )" @click="leaveOut( [ r ] )">Leave out</button>
					</li>
				</ul>
				<button v-if="repeats.length > 1" type="button" class="iw-linkbtn" @click="leaveOut( repeats )">Leave out all {{ repeats.length }}</button>
			</cdx-message>
			<cdx-message v-if="done && archives.length" type="warning" inline>
				<p>These match <strong>deleted</strong> files, so we’ll skip them:</p>
				<ul class="iw-dupe-list">
					<li v-for="r in archives" :key="r.candidate.url">
						{{ r.candidate.title || r.candidate.url }}<template v-if="r.duplicateArchiveOf"> →
							<a :href="pageUrl( 'File:' + r.duplicateArchiveOf )" target="_blank" rel="noopener">{{ r.duplicateArchiveOf }}</a>
						</template>
					</li>
				</ul>
			</cdx-message>
			<cdx-message v-if="done && rejects.length" type="error" inline>
				<p>These can’t be uploaded, so we’ll skip them:</p>
				<ul class="iw-dupe-list">
					<li v-for="r in rejects" :key="r.candidate.url">
						{{ r.candidate.title || r.candidate.url }} — {{ r.error }}
					</li>
				</ul>
			</cdx-message>
		</template>

		<div class="iw-stage__actions">
			<template v-if="stashing">
				<cdx-button weight="quiet" action="destructive" @click="cancelStash">Cancel</cdx-button>
			</template>
			<template v-else-if="done">
				<cdx-button weight="quiet" @click="repick">‹ Change selection</cdx-button>
				<cdx-button v-if="failedCount" @click="retryFailed">Retry {{ failedCount }} failed</cdx-button>
				<cdx-button weight="primary" action="progressive" :disabled="!keptCount" @click="finish">Continue</cdx-button>
			</template>
			<template v-else>
				<cdx-button
					weight="primary"
					action="progressive"
					:disabled="!selected.size"
					@click="startStash"
				>Add {{ selected.size }} photo{{ selected.size === 1 ? '' : 's' }}</cdx-button>
			</template>
		</div>
	</div>
</template>

<script>
// Album/category imports only — picking which photos are even worth tagging
// effort, BEFORE any bytes are fetched. `candidates` are the raw /imagefetch
// collection response (url/title/thumbUrl, no bytes): the grid hotlinks
// thumbUrl straight from the source's own CDN (Flickr's url_s, Commons'
// Special:FilePath) exactly the way UploadWizard's mw.FlickrChecker does its
// selection grid — no server round-trip, no secrets involved.
//
// Committing ("Add N photos") is where the real work happens: each kept
// candidate resolves through the SAME api.fetchRemote + api.stashFile pair
// Upload uses for a single pasted link, run through api.runPool so up to
// api.FETCH_CONCURRENCY fetch+stash chains are in flight at once (the stashes
// themselves stay at api.CONCURRENCY, as UploadWizard's ConcurrentQueue). Only
// fully-resolved, already-stashed
// records are handed back on `confirm`; a candidate that fails to fetch/stash
// stays as a "Failed" row the user can re-run with "Retry failed", or leave to
// be skipped on Continue.
const { defineComponent, reactive, ref, computed, watch } = require( 'vue' );
const { CdxButton, CdxIcon, CdxProgressBar, CdxMessage, CdxInfoChip } = require( '@wikimedia/codex' );
const { cdxIconCheck } = require( './icons.json' );
const api = require( './image-wizard-api.js' );
const flickr = require( './image-wizard-flickr.js' );

function pageUrl( title ) {
	if ( window.mw && mw.util && mw.util.getUrl ) { return mw.util.getUrl( title ); }
	const path = ( window.mw && mw.config.get( 'wgArticlePath' ) ) || '/wiki/$1';
	return path.replace( '$1', encodeURIComponent( title.replace( / /g, '_' ) ) );
}

module.exports = exports = defineComponent( {
	name: 'ImageWizardCullStage',
	components: { CdxButton, CdxIcon, CdxProgressBar, CdxMessage, CdxInfoChip },

	props: {
		candidates: { type: Array, default: function () { return []; } },
		// Free slots under the queue ceiling, from main. Capping the SELECTION is
		// what matters: a candidate only costs a fetch+stash once committed, so
		// refusing it here is what keeps a 1,000-photo album from becoming a
		// 1,000-photo upload run.
		remaining:  { type: Number, default: api.MAX_QUEUE },
		// Source URLs of keepers the user removed after this stage, from main.
		// They leave the selection and the kept rows here too.
		dropped:    { type: Array, default: function () { return []; } }
	},
	emits: [ 'confirm' ],

	setup( props, { emit } ) {
		const selected = reactive( new Set() ); // indices into props.candidates
		const stashing = ref( false );
		const done     = ref( false );
		const progress = reactive( { done: 0, total: 0 } );
		const results  = ref( [] ); // [{ candidate, status:'ok'|'error', filekey?, thumb?, exif?, source? }]
		let cancelRequested = false;

		// Rows whose candidate carried no collection thumb (a Flickr photo with no
		// url_s) fall back to a server-rendered preview of the stashed copy —
		// still nothing held client-side. Batched, and never rejects: a filekey
		// that won't thumbnail simply stays previewless, which the queue template
		// already renders (v-if="r.thumb").
		function resolveThumbs() {
			const need = results.value.filter( ( r ) => !r.thumb && r.filekey );
			if ( !need.length ) { return; }
			api.stashThumbUrls( need.map( ( r ) => r.filekey ) ).then( function ( map ) {
				results.value = results.value.map( ( r ) => (
					( !r.thumb && r.filekey && map[ r.filekey ] )
						? Object.assign( {}, r, { thumb: map[ r.filekey ] } )
						: r
				) );
			} );
		}

		// True once the pick is full — further candidates can't be added until
		// something is deselected. Deselecting always works, so the user is never
		// stuck.
		const atLimit = computed( () => selected.size >= props.remaining );

		// Slots can be taken elsewhere while this grid sits in <keep-alive> — Back
		// to Upload, drop more files, forward again — leaving a selection that no
		// longer fits. Trim it to size (dropping the last-ranked picks) so
		// "selected fits in remaining" always holds; otherwise confirmCull's
		// backstop would silently discard photos this stage had already fetched
		// AND stashed, which is real work thrown away with nothing said.
		watch( () => props.remaining, function ( r ) {
			if ( selected.size <= r ) { return; }
			Array.from( selected ).sort( ( a, b ) => a - b ).slice( r )
				.forEach( ( i ) => selected.delete( i ) );
		} );

		// A photo removed in a later stage has to stay removed through Back and
		// Continue. Its stashed copy is let go with it: picking it again fetches
		// afresh, which is rare enough not to matter.
		watch( () => props.dropped, function ( urls ) {
			if ( !urls || !urls.length ) { return; }
			const gone = new Set( urls );
			props.candidates.forEach( function ( c, i ) {
				if ( gone.has( c.url ) ) { selected.delete( i ); }
			} );
			results.value = results.value.filter( ( r ) => !gone.has( r.candidate.url ) );
		}, { immediate: true } );

		// "Select all" means "as many as will fit", taking them in album order.
		function selectAll() {
			props.candidates.forEach( function ( c, i ) {
				if ( selected.size < props.remaining ) { selected.add( i ); }
			} );
		}
		function selectNone() { selected.clear(); }
		function toggle( i ) {
			if ( selected.has( i ) ) { selected.delete( i ); return; }
			if ( selected.size >= props.remaining ) { return; }
			selected.add( i );
		}

		const failedCount = computed( () => results.value.filter( ( r ) => r.status === 'error' ).length );
		const keptCount   = computed( () => results.value.filter( ( r ) => r.status === 'ok' ).length );
		// Duplicates are neither keepers nor retryable errors — they're already on
		// the wiki, so they list separately and are simply skipped on Continue.
		const duplicates  = computed( () => results.value.filter( ( r ) => r.status === 'duplicate' ) );
		// Same, but for bytes matching a previously deleted file.
		const archives    = computed( () => results.value.filter( ( r ) => r.status === 'duplicate-archive' ) );
		// Kept, but the same Flickr photo is on the wiki already with other bytes.
		const repeats     = computed( () => results.value.filter( ( r ) => r.status === 'ok' && r.onWiki && r.onWiki.length ) );
		function leaveOut( rows ) {
			const gone = new Set( rows.map( ( r ) => r.candidate.url ) );
			props.candidates.forEach( function ( c, i ) { if ( gone.has( c.url ) ) { selected.delete( i ); } } );
			results.value = results.value.filter( ( r ) => !gone.has( r.candidate.url ) );
		}
		// Permanently unusable (bad/mislabeled/oversize file) — skipped, not retried.
		const rejects     = computed( () => results.value.filter( ( r ) => r.status === 'rejected' ) );

		function rowStatus( r ) {
			switch ( r.status ) {
				case 'error':             return 'error';
				case 'rejected':          return 'error';
				case 'duplicate':         return 'warning';
				case 'duplicate-archive': return 'warning';
				default:                  return 'success';
			}
		}
		function rowLabel( r ) {
			switch ( r.status ) {
				case 'error':             return 'Failed';
				case 'rejected':          return 'Can’t upload';
				case 'duplicate':         return 'Already on wiki';
				case 'duplicate-archive': return 'Matches a deleted file';
				default:                  return 'Ready';
			}
		}

		// Fetch-one/stash-one for a single candidate, resolving to its result row
		// (never throws — a failure becomes an 'error' row so it stays retryable).
		async function stashOne( c ) {
			try {
				const fetched = await api.fetchRemote( c.url );
				if ( fetched.kind !== 'item' ) {
					throw new Error( 'That link leads to another album, not a single photo.' );
				}
				const meta = fetched.metadata;
				if ( flickr.wasRefused( fetched ) ) {
					return { candidate: c, status: 'rejected', error: 'Flickr won’t send us this photo. Download it from Flickr, then add the file on the Upload step.' };
				}
				// Same pre-flight as a local pick, applied once the bytes are in hand
				// (empty / oversize / unaccepted extension) — a rejected candidate
				// becomes an 'error' row so it never reaches the stash.
				const bad = api.validateUpload( {
					name: meta.suggestedFileName || c.title || c.url,
					size: fetched.blob.size,
					type: fetched.blob.type
				} );
				if ( bad ) { return { candidate: c, status: 'rejected', error: bad.message }; }
				const seen = flickr.filesShowing( meta );
				const ext  = api.extFromFilename( meta.suggestedFileName || c.url );
				const r    = await api.stashFile( fetched.blob, ext );
				if ( r.duplicates ) {
					// A byte-identical match already on the wiki isn't a failure —
					// surface it as its own 'duplicate' row (warning, with links to the
					// existing file), mirroring the single-upload stage, so it never
					// reads as "Failed" and never lands in the retryable-error set.
					// filekey rides along purely so a thumb can be resolved below.
					return {
						candidate: c, status: 'duplicate', duplicateOf: r.duplicates,
						filekey: r.filekey, thumb: c.thumbUrl || null
					};
				}
				// Byte-identical to a DELETED file — a distinct blocking case, also
				// skipped on Continue (never re-upload something an admin removed).
				if ( r.duplicateArchive !== null && r.duplicateArchive !== undefined ) {
					return {
						candidate: c, status: 'duplicate-archive',
						duplicateArchiveOf: r.duplicateArchive || null,
						filekey: r.filekey, thumb: c.thumbUrl || null
					};
				}
				return {
					candidate: c, status: 'ok', filekey: r.filekey,
					// The extension the bytes were stashed under, carried all the way
					// to publish. The row's display name is the source's TITLE and
					// usually has no extension, so without this a fetched .png
					// published as .jpg and failed MediaWiki's mime check at unstash.
					stashExt: ext,
					// The collection thumb the selection grid just drew — already in
					// browser cache, costs nothing, and needs no round-trip. Holding
					// URL.createObjectURL( fetched.blob ) here instead would pin every
					// full-size original in memory until Finish (gigabytes across an
					// album) purely to draw 150px previews. resolveThumbs fills in the
					// stragglers that have no collection thumb.
					thumb:  c.thumbUrl || null,
					onWiki: await seen,
					small:  flickr.smallCopyFrom( meta ),
					exif:   api.exifFromMetadata( meta ),
					source: api.buildFetchedSource( meta )
				};
			} catch ( err ) {
				// A verification/content failure is permanent — a bad or mislabeled
				// file (e.g. a Flickr .jpg that's really a video) can't be fixed by
				// retrying, so it's 'rejected' (skipped) rather than a retryable error.
				const status = ( err && err.permanent ) ? 'rejected' : 'error';
				return { candidate: c, status: status, error: String( ( err && err.message ) || err ) };
			}
		}

		// Run the fetch/stash loop over a list of candidates. On a retry the rows
		// already exist, so each result is spliced back over its old row; when
		// `preserve` is set (a re-commit that reused earlier keepers) existing
		// results are kept and the fetched rows appended; otherwise results start
		// empty. Either way the list is re-sorted into candidate order at the end.
		async function runStash( picked, isRetry, preserve ) {
			cancelRequested = false;
			if ( !isRetry && !preserve ) { results.value = []; }
			if ( !picked.length ) {
				// Nothing new to fetch (everything was reused) — just show the
				// done view over the preserved rows.
				done.value = true;
				return;
			}
			progress.total = picked.length;
			progress.done  = 0;
			stashing.value = true;
			done.value     = false;

			// Up to FETCH_CONCURRENCY fetch+stash chains in flight at once; the stash
			// half is capped at CONCURRENCY inside api.stashFile. stashOne never throws — each candidate resolves to an
			// 'ok'/'error' row — so the pool's own error capture is never exercised.
			// Rows land in completion order; the candidate-order re-sort below fixes
			// that. Cancel stops scheduling new fetches; in-flight ones settle.
			await api.runPool( picked, api.FETCH_CONCURRENCY, async function ( c ) {
				if ( cancelRequested ) { return; }
				const row = await stashOne( c );
				const idx = isRetry ? results.value.findIndex( ( r ) => r.candidate.url === c.url ) : -1;
				if ( idx !== -1 ) { results.value.splice( idx, 1, row ); } else { results.value.push( row ); }
				progress.done += 1;
			}, () => cancelRequested );

			stashing.value = false;
			if ( cancelRequested ) { return; }
			// Reused keepers and freshly-fetched rows may be out of order — put the
			// queue back into candidate order so it reads top-to-bottom.
			const rank = new Map( props.candidates.map( ( c, i ) => [ c.url, i ] ) );
			results.value = results.value.slice().sort(
				( a, b ) => ( rank.get( a.candidate.url ) || 0 ) - ( rank.get( b.candidate.url ) || 0 )
			);
			done.value = true;
			// Fire-and-forget: rows render immediately on their collection thumbs,
			// and the few without one fill in when the batch returns.
			resolveThumbs();
		}

		function startStash() {
			const picked = props.candidates.filter( ( c, i ) => selected.has( i ) );
			// Reuse any keepers already stashed on an earlier pass — this survives
			// a "Change selection" round-trip and, via <keep-alive>, any Back nav:
			// carry over their 'ok' rows and only fetch candidates we don't yet
			// have, so an unchanged selection re-commits with zero refetching.
			const pickedUrls = new Set( picked.map( ( c ) => c.url ) );
			const reused     = results.value.filter( ( r ) => r.status === 'ok' && pickedUrls.has( r.candidate.url ) );
			const reusedUrls = new Set( reused.map( ( r ) => r.candidate.url ) );
			results.value = reused;
			runStash( picked.filter( ( c ) => !reusedUrls.has( c.url ) ), false, true );
		}

		// Return from the done view to the selection grid with the prior picks
		// still highlighted. Kept 'ok' rows stay in `results`, so re-committing an
		// unchanged selection reuses them; only newly-added picks get fetched.
		function repick() { done.value = false; }

		// Re-run only the rows that failed, replacing them in place.
		function retryFailed() {
			const failed = results.value.filter( ( r ) => r.status === 'error' ).map( ( r ) => r.candidate );
			runStash( failed, true );
		}

		function cancelStash() { cancelRequested = true; }

		function finish() {
			const kept = results.value.filter( ( r ) => r.status === 'ok' ).map( ( r ) => ( {
				name:      r.candidate.title || r.candidate.url,
				thumb:     r.thumb,
				exif:      r.exif,
				source:    r.source,
				sourceUrl: r.candidate.url,
				stashExt:  r.stashExt,
				small:     r.small,
				filekey:   r.filekey
			} ) );
			emit( 'confirm', kept );
		}

		return {
			selected, atLimit, stashing, done, progress, results, failedCount, keptCount, duplicates, repeats, leaveOut, archives, rejects,
			rowStatus, rowLabel, pageUrl,
			selectAll, selectNone, toggle, startStash, retryFailed, cancelStash, repick, finish,
			cdxIconCheck, MAX_QUEUE: api.MAX_QUEUE
		};
	}
} );
</script>
