<template>
	<div class="iw-gate">

		<!-- Blocked: signing in is no help, so no login affordance at all —
		     only the block's own terms, which is the sole actionable thing. -->
		<template v-if="access.block">
			<h3 class="iw-gate__title">Your account can’t upload right now</h3>
			<cdx-message type="error" inline>
				<p v-if="access.block.reason">This account is blocked: {{ access.block.reason }}</p>
				<p v-else>This account is currently blocked from editing.</p>
				<p v-if="expiryText">{{ expiryText }}</p>
			</cdx-message>
			<p class="iw-gate__body">
				If you think this is a mistake, raise it at the
				<a :href="pageUrl( 'Coasterpedia:Community portal' )">community portal</a>.
			</p>
		</template>

		<!-- Anything else: the page was loaded by an account that could upload,
		     and the wiki now says otherwise — signed out in another tab, most
		     likely. A reload settles which it is: signed out, the gadget doesn't
		     load at all and the page's own sign-in link takes over. -->
		<template v-else>
			<h3 class="iw-gate__title">Couldn’t confirm your account can upload</h3>
			<p class="iw-gate__body">
				Reload the page to try again. If you’ve signed out in another tab, sign back in first.
			</p>
		</template>

	</div>
</template>

<script>
// The wizard's front door, shown INSTEAD of the stepper and stages when
// api.checkUploadAccess says no.
//
// The gadget only loads for accounts holding `upload`, so signed-out visitors and
// accounts without the right never get this far — Template:ImageWizard and the
// plain links Lua renders handle them server-side. What still reaches here is a
// BLOCK (gadget load conditions ignore blocks), plus the rare page left open
// across a sign-out, which gets a short fallback rather than its own journey.
//
// Nothing here is destructive to navigate away from: the gate only ever renders
// before a file has been picked, so there is no queue to lose. (A session that
// lapses MID-flow is a different problem, handled in-place by the Upload stage's
// 'auth' state.)
const { defineComponent, computed } = require( 'vue' );
const { CdxMessage } = require( '@wikimedia/codex' );

function pageUrl( title ) {
	if ( window.mw && mw.util && mw.util.getUrl ) { return mw.util.getUrl( title ); }
	const path = ( window.mw && mw.config.get( 'wgArticlePath' ) ) || '/wiki/$1';
	return path.replace( '$1', encodeURIComponent( String( title ).replace( / /g, '_' ) ) );
}

module.exports = exports = defineComponent( {
	name: 'ImageWizardAuthGate',
	components: { CdxMessage },

	props: {
		// The resolved { ok, loggedIn, name, missing, block } from checkUploadAccess.
		access: { type: Object, required: true }
	},

	setup( props ) {
		const expiryText = computed( () => {
			const e = props.access.block && props.access.block.expiry;
			if ( !e ) { return ''; }
			// MediaWiki spells an indefinite block several ways.
			if ( /^(infinit|indefinit|never)/i.test( e ) ) { return 'This block does not expire.'; }
			const d = new Date( e );
			return isNaN( d.getTime() ) ? '' : 'This block expires on ' + d.toLocaleString() + '.';
		} );

		return { expiryText, pageUrl };
	}
} );
</script>
