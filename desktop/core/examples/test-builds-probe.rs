//! Lists the test builds as Sato Setup's Developer page would: SATO_GITHUB_TOKEN=... cargo run --example test-builds-probe
#[tokio::main]
async fn main() {
    let l = sato_setup_core::devbuilds::list(true).await.expect("list");
    println!("{} of {} builds, branches {:?}", l.builds.len(), l.total, l.branches.len());
    for b in l.builds.iter().take(8) {
        println!("{:?} {} #{} {} {} {:?} pr={:?} {}MB", b.state, b.workflow, b.run_number, b.branch, b.short_sha(), b.actor, b.pr.as_ref().map(|p| p.number), b.size / 1_000_000);
    }
}
