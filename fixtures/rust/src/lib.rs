//! A tiny crate sekisho runs its Rust checks against.

/// Why a traveller could not be checked.
#[derive(Debug, PartialEq, Eq)]
pub enum CheckpointError {
    /// The traveller gave no name.
    NoName,
}

/// Lets a traveller through the checkpoint only with papers.
pub fn pass(traveller: &str, papers: bool) -> Result<String, CheckpointError> {
    if traveller.is_empty() {
        return Err(CheckpointError::NoName);
    }
    Ok(if papers {
        format!("{traveller} may pass")
    } else {
        format!("{traveller} is turned back")
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn papers_let_you_pass() {
        assert_eq!(pass("Basho", true).unwrap(), "Basho may pass");
    }

    #[test]
    fn no_papers_turns_you_back() {
        assert_eq!(pass("Basho", false).unwrap(), "Basho is turned back");
    }

    #[test]
    fn a_traveller_needs_a_name() {
        assert_eq!(pass("", true), Err(CheckpointError::NoName));
    }
}
