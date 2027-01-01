<template>
	<div class="iw-stage iw-stage--finish">
		<div v-if="phase === 'publishing'" class="iw-progress">
			<span class="iw-progress__text">Publishing {{ progress.done }} of {{ progress.total }}…</span>
			<cdx-progress-bar :aria-label="'Publishing'" inline></cdx-progress-bar>
		</div>

		<div v-else class="iw-finish">
			<cdx-message v-if="publishedCount && inplace" type="success" :fade-in="true" inline>
				Done. {{ publishedCount > 1 ? 'Your photos are' : 'Your photo is' }} on the page.
			</cdx-message>
			<cdx-message v-else-if="publishedCount" type="success" :fade-in="true" inline>
				{{ publishedCount }} photo(s) published and live.
			</cdx-message>
			<cdx-message v-if="errorCount" type="error" inline>
				{{ errorCount }} couldn't be published. Retry below, or press Upload more to start again.
			</cdx-message>
			<cdx-message v-if="skippedCount" type="warning" inline>
				{{ skippedCount }} skipped, because they never finished uploading.
			</cdx-message>

			<ul class="iw-finish__list">
				<li v-for="r in results" :key="r.id" class="iw-finish__item">
					<img v-if="thumbFor( r.id )" :src="thumbFor( r.id )" class="iw-queue__thumb" alt="">
					<div class="iw-finish__meta">
						<span class="iw-finish__title">{{ r.title || nameFor( r.id ) }}</span>
						<div v-if="r.status === 'published'" class="iw-finish__links">
							<a :href="pageUrl( 'File:' + r.title )" target="_blank" rel="noopener">View file page</a>
							<a v-if="placedPage( r )" :href="pageUrl( placedPage( r ) )" target="_blank" rel="noopener">
								View {{ placedLabel( r ) }}
							</a>
						</div>
						<span v-if="r.status === 'error'" class="iw-finish__err">{{ r.error }}</span>
						<span v-else-if="r.status === 'skipped'" class="iw-finish__skip">
							Skipped, because it never finished uploading.
						</span>
						<span v-else-if="r.renamedFrom" class="iw-finish__renamed">
							Renamed from “{{ stripExt( r.renamedFrom ) }}” , because that title was taken while you were publishing.
						</span>
						<span v-if="r.status === 'published' && r.droppedLinks" class="iw-finish__renamed">
							Published without the link to {{ r.droppedLinks }} in its credit or description, because the wiki blocks links to that site.
						</span>
					</div>
				</li>
			</ul>

			<div class="iw-stage__actions">
				<cdx-button v-if="errorCount" @click="retryFailed">Retry {{ errorCount }} failed</cdx-button>
				<!-- In place there is nowhere to go but back to the article, and the
				     article is still showing the render it had before the photo
				     existed — so the exit is the thing that fixes that, not a
				     second upload. "Upload more" would also mean re-answering a
				     Source step for photos of the same ride, which the drop target
				     on the refreshed page does better. -->
				<cdx-button v-if="inplace" weight="primary" action="progressive" @click="$emit( 'close' )">
					{{ publishedCount ? 'Show me' : 'Close' }}
				</cdx-button>
				<cdx-button v-else weight="primary" action="progressive" @click="$emit( 'reset' )">Upload more</cdx-button>
			</div>
		</div>
	</div>
</template>

<script>
// Terminal stage. On entry it publishes everything (taggable + provisional
// bypass photos): allocate zero-padded titles up front, then unstash each into
// its File page with the edge in the wikitext. Frames the result as already
// live — each photo links to its File page, and to the ride/park page when the
// subject placed it there. Anything that failed to publish can be re-published
// in place via "Retry failed" (local picks and URL/album photos alike, since
// both publish by filekey here); "Upload more" resets the wizard.
const { defineComponent, ref, reactive, computed, onMounted } = require( 'vue' );
const { CdxProgressBar, CdxMessage, CdxButton } = require( '@wikimedia/codex' );
const api = require( './image-wizard-api.js' );

function pageUrl( title ) {
	if ( window.mw && mw.util && mw.util.getUrl ) { return mw.util.getUrl( title ); }
	const path = ( window.mw && mw.config.get( 'wgArticlePath' ) ) || '/wiki/$1';
	return path.replace( '$1', encodeURIComponent( title.replace( / /g, '_' ) ) );
}

module.exports = exports = defineComponent( {
	name: 'ImageWizardFinishStage',
	components: { CdxProgressBar, CdxMessage, CdxButton },

	props: {
		files:   { type: Array, default: function () { return []; } },
		skipped: { type: Array, default: function () { return []; } },
		// 'inplace' when the run was opened over an article: the terminus is the
		// article, not another upload.
		mode:    { type: String, default: 'full' }
	},

	emits: [ 'reset', 'published', 'close' ],

	setup( props, { emit } ) {
		const inplace  = computed( () => props.mode === 'inplace' );
		const all      = props.files.concat( props.skipped );
		const phase    = ref( 'publishing' );
		const progress = reactive( { done: 0, total: all.length } );
		const results  = ref( [] );

		const publishedCount = computed( () => results.value.filter( ( r ) => r.status === 'published' ).length );
		const errorCount     = computed( () => results.value.filter( ( r ) => r.status === 'error' ).length );
		const skippedCount   = computed( () => results.value.filter( ( r ) => r.status === 'skipped' ).length );

		function thumbFor( id ) { const f = all.find( ( x ) => x.id === id ); return f && f.thumb; }
		function nameFor( id ) { const f = all.find( ( x ) => x.id === id ); return ( f && f.name ) || 'Photo'; }
		function stripExt( name ) { return String( name == null ? '' : name ).replace( /\.[^.]+$/, '' ); }

		// The first attraction on the photo, tolerating the older single `ride`
		// (mirrors ridesOf in the api). Reading only `s.ride` missed every photo
		// tagged through the multi-ride picker — and a park-less subject (a
		// travelling / standalone ride) has nothing BUT rides, so it would always
		// have shown as unplaced.
		function firstRide( s ) {
			if ( Array.isArray( s.rides ) ) { return s.rides.filter( Boolean )[ 0 ] || null; }
			return s.ride || null;
		}
		function placedPage( r ) {
			const s = r.subject || {};
			const ride = firstRide( s );
			if ( ride && ride.page ) { return ride.page; }
			if ( s.park && s.park.page ) { return s.park.page; }
			return null;
		}
		function placedLabel( r ) {
			const s = r.subject || {};
			const ride = firstRide( s );
			if ( ride && ride.page ) { return ride.name || ride.page; }
			if ( s.park && s.park.page ) { return s.park.name || s.park.page; }
			return '';
		}

		// Publish a set of records, flipping to the progress view for the run and
		// resolving to their result rows. A whole-batch throw (e.g. title
		// allocation failing) is turned into per-record errors so those photos
		// stay retryable rather than vanishing.
		function publish( photos ) {
			progress.total = photos.length;
			progress.done  = 0;
			phase.value    = 'publishing';
			return api.publishBatch( photos, function ( done ) { progress.done = done; } )
				.catch( function ( err ) {
					return photos.map( function ( f ) {
						return { id: f.id, status: 'error', error: String( ( err && err.message ) || err ) };
					} );
				} );
		}

		// Anything live is worth telling the host about: an in-place run's dialog
		// uses it to decide that closing means "purge the article and reload"
		// rather than "just close".
		function announce( res ) {
			const live = ( res || [] ).filter( function ( r ) { return r.status === 'published'; } );
			if ( live.length ) { emit( 'published', live ); }
			countResult( 'Published', live.length );
			countResult( 'Failed to publish', ( res || [] ).filter( function ( r ) { return r.status === 'error'; } ).length );
		}

		// Matomo events, valued by the number of photos, queued until matomo.js
		// loads. A retry counts again, for the photos it retried.
		function countResult( action, n ) {
			if ( n ) {
				( window._paq = window._paq || [] ).push( [ 'trackEvent', 'Image wizard', action,
					inplace.value ? 'In place' : 'Full', n ] );
			}
		}

		onMounted( function () {
			if ( !all.length ) { phase.value = 'done'; return; }
			publish( all ).then( function ( res ) {
				results.value = res;
				phase.value = 'done';
				announce( res );
			} );
		} );

		// Re-publish only the photos that errored, then splice their fresh rows
		// back over the old ones (order preserved). Each retried photo re-uploads
		// its committed title; if that title was taken in the meantime, publishItem
		// scans the stem and bumps to a free number (flagged as renamed) rather
		// than colliding. 'skipped' rows (never stashed) have no bytes to retry and
		// are intentionally excluded.
		function retryFailed() {
			const failedIds = results.value
				.filter( function ( r ) { return r.status === 'error'; } )
				.map( function ( r ) { return r.id; } );
			if ( !failedIds.length ) { return; }
			const photos = all.filter( function ( f ) { return failedIds.indexOf( f.id ) !== -1; } );
			publish( photos ).then( function ( res ) {
				const byId = new Map( res.map( function ( r ) { return [ r.id, r ]; } ) );
				results.value = results.value.map( function ( r ) { return byId.get( r.id ) || r; } );
				phase.value = 'done';
				announce( res );
			} );
		}

		return {
			inplace, phase, progress, results,
			publishedCount, errorCount, skippedCount,
			thumbFor, nameFor, stripExt, placedPage, placedLabel, pageUrl, retryFailed
		};
	}
} );
</script>
